// Grand Line - native macOS app.
//
// F-04 of full review 4: tasks, notes, links, sticky notes and runbooks in
// Spotlight. Run with `FM_RUN_SPOTLIGHT_INDEX_TESTS=1 .build/debug/GrandLine`.
//
// Headless. The real Core Spotlight index is never written: the indexer is
// handed a recording sink.
//
// What it pins:
//
//  - **What is indexed**: open tasks with their project, due date and
//    checklist; not completed ones; notes with their folder; links, sticky
//    notes and runbooks. A kind turned off in Settings is left out.
//  - **Titles only while locked**, and nothing at all under "Nothing" - read
//    off what the sink was actually handed.
//  - **A result chosen while locked waits for the unlock** (GL-09), says on
//    the lock screen what it will open, and then opens it.
//  - **Source guards**: the indexer is built from the five stores and never
//    from the vault, and the app delegate answers Spotlight's activity.
//  - **A rebuild writes only what changed** (FR5-PF-01 of full review 5): an
//    unchanged rebuild sends nothing, a changed item is written by its
//    identifier and a removed one deleted by its identifier, the index is
//    never emptied on the way, the ledger carries across a relaunch, a lost
//    ledger or a refused write resets the index once, everything is written
//    again once a day, and the background and timer triggers run at most
//    once a minute.
//  - **The locked form at rest** (FR5-S-02 of full review 5): with a
//    password required, the index holds previews only while the app is
//    unlocked and in front. Going to the background strips them at once,
//    without reading a store and inside the once-a-minute limit; quitting
//    writes the locked form; a strip never races a write already with the
//    index; and without a password nothing changes.

#if FM_SELFTESTS

import AppKit
import CoreSpotlight

enum SpotlightIndexSelfTest {

    static func run() -> Bool {
        var ok = true
        let saved = (AppSettings.shared.spotlightEnabled, AppSettings.shared.spotlightDisabledKinds,
                     AppSettings.shared.spotlightLockedMode)
        let wasLocked = AppLockGate.shared.isLocked
        defer {
            AppSettings.shared.spotlightEnabled = saved.0
            AppSettings.shared.spotlightDisabledKinds = saved.1
            AppSettings.shared.spotlightLockedMode = saved.2
            AppLockGate.shared.setLocked(wasLocked)
        }
        let cases: [(String, () -> String?)] = [
            ("entries from the stores", test_entries),
            ("a kind turned off is left out", test_disabledKind),
            ("identifiers round-trip", test_identifiers),
            ("locked shows titles only, or nothing", test_lockedVisibility),
            ("the indexer writes what the lock allows", test_indexerWrites),
            ("a result chosen while locked opens after unlock", test_lockedOpen),
            ("never the vault; the delegate answers Spotlight", test_sourceGuards),
            ("an unchanged rebuild writes nothing", test_unchangedRebuildWritesNothing),
            ("a change is written by identifier, never emptying the index", test_changesByIdentifier),
            ("the ledger carries across a relaunch", test_ledgerAcrossRelaunch),
            ("a refused write resets the index next time", test_refusedWriteResets),
            ("everything is written again once a day", test_dailyRefresh),
            ("background rebuilds run at most once a minute", test_onceAMinute),
            ("the plan's own branches", test_plan),
            ("with a password, previews only while in front", test_restingForm),
            ("the background strips previews at once", test_backgroundStripsAtOnce),
            ("quit leaves the locked form", test_quitLeavesLockedForm),
            ("a strip waits for the write before it", test_writesOneAtATime),
        ]
        for (name, body) in cases {
            if let failure = body() { fail("[spotlight] \(name): \(failure)", &ok) } else { print("[spotlight] PASS \(name)") }
        }
        print(ok ? "[spotlight] ALL PASS" : "[spotlight] FAILED")
        return ok
    }

    /// Stands in for Core Spotlight, and keeps what the index would hold, so
    /// a case reads the index's contents rather than the calls that built it.
    final class RecordingSink: SpotlightSink {
        /// The index's contents, by identifier.
        var items: [String: SpotlightEntry] = [:]
        var resets = 0
        var updates = 0
        var removals = 0
        var upserted = 0
        var deleted = 0
        /// Set to make the next update fail, the way a full index would.
        var failNextUpdate = false
        /// FR5-S-02: set to keep each update with the "index" until
        /// `releaseHeld()`, the way Core Spotlight answers later.
        var holdUpdates = false
        private var held: [() -> Void] = []
        var heldCount: Int { held.count }
        func releaseHeld() {
            let now = held
            held = []
            now.forEach { $0() }
        }
        /// Every call, in order: "reset", "update", "removeAll".
        var calls: [String] = []

        var contents: [SpotlightEntry] { items.values.sorted { $0.identifier < $1.identifier } }

        func replace(with entries: [SpotlightEntry], completion: @escaping (Bool) -> Void) {
            calls.append("reset")
            resets += 1
            items = [:]
            for entry in entries { items[entry.identifier] = entry }
            completion(true)
        }
        func update(upserts: [SpotlightEntry], deletions: [String], completion: @escaping (Bool) -> Void) {
            if holdUpdates {
                calls.append("update(held)")
                held.append { [weak self] in
                    self?.holdUpdates = false
                    self?.update(upserts: upserts, deletions: deletions, completion: completion)
                    self?.holdUpdates = true
                    self?.calls.removeLast()
                }
                return
            }
            calls.append("update")
            updates += 1
            if failNextUpdate {
                failNextUpdate = false
                completion(false)
                return
            }
            for entry in upserts { items[entry.identifier] = entry }
            upserted += upserts.count
            for id in deletions { items[id] = nil }
            deleted += deletions.count
            completion(true)
        }
        func removeAll(completion: @escaping () -> Void) {
            calls.append("removeAll")
            removals += 1
            items = [:]
            completion()
        }
    }

    final class MemoryLedger: SpotlightLedgerStore {
        var stored = SpotlightLedger()
        var saves = 0
        func load() -> SpotlightLedger { stored }
        func save(_ ledger: SpotlightLedger) {
            saves += 1
            stored = ledger
        }
    }

    static func sources() -> SpotlightIndex.Sources {
        var project = ShiftProject.fresh()
        project.name = "Infra hardening"
        var open = ShiftTask.fresh()
        open.title = "Renew the staging TLS certificate"
        open.projectID = project.id
        open.dueDate = "2026-11-23"
        open.priority = .high
        open.description = "Waiting on the CA to sign. Edge proxies first, then the bastion."
        open.subtasks = [ShiftSubtask(id: "a", title: "Generate the CSR", done: true),
                         ShiftSubtask(id: "b", title: "CA signs it", done: false)]
        var done = ShiftTask.fresh()
        done.title = "Upgrade Postgres on staging"
        done.status = .completed
        let note = StickyNote(id: "s1", title: "", text: "cert-manager: renewBefore 720h on staging",
                              color: .pink, x: 0, y: 0, width: 200, height: 200, rotationDegrees: 0, createdAt: Date())
        return SpotlightIndex.Sources(tasks: [open, done], followUps: [], projects: [project],
                                      pages: [NotebookPage(id: "edge-architecture/tls", title: "TLS termination",
                                                           content: "Short-lived certificates in practice", modifiedAt: Date())],
                                      links: [], stickies: [note],
                                      runbooks: [DocsRunbook(id: "rb1", title: "Rotate a TLS certificate",
                                                             content: "1. Check the expiry", modifiedAt: Date())])
    }

    static func test_entries() -> String? {
        let entries = SpotlightIndex.entries(from: sources(), enabled: Set(SpotlightEntry.Kind.allCases))
        guard let task = entries.first(where: { $0.kind == .task }) else { return "no task entry" }
        guard !entries.contains(where: { $0.title == "Upgrade Postgres on staging" }) else {
            return "a completed task was indexed"
        }
        for needle in ["Infra hardening", "Due 2026-11-23", "High priority", "Checklist 1 of 2 done", "Waiting on the CA"]
        where !task.detail.contains(needle) {
            return "the task preview is missing \(needle): \(task.detail)"
        }
        guard entries.contains(where: { $0.kind == .note && $0.title.hasSuffix("\u{203A} TLS termination") }) else {
            return "the note should carry its folder: \(entries.map(\.title))"
        }
        guard entries.contains(where: { $0.kind == .sticky && $0.title == "cert-manager: renewBefore 720h on staging" }) else {
            return "an untitled sticky should fall back to its first line"
        }
        guard entries.contains(where: { $0.kind == .runbook }) else { return "no runbook entry" }
        return nil
    }

    static func test_disabledKind() -> String? {
        var kinds = Set(SpotlightEntry.Kind.allCases)
        kinds.remove(.runbook)
        let entries = SpotlightIndex.entries(from: sources(), enabled: kinds)
        return entries.contains(where: { $0.kind == .runbook }) ? "a turned-off kind was indexed" : nil
    }

    static func test_identifiers() -> String? {
        guard let parsed = SpotlightEntry.parse(identifier: "note:edge/tls:termination"),
              parsed.kind == .note, parsed.recordID == "edge/tls:termination" else { return "an id with a colon did not survive" }
        if SpotlightEntry.parse(identifier: "vault:abc") != nil { return "an unknown kind parsed" }
        if SpotlightEntry.parse(identifier: "task:") != nil { return "an empty id parsed" }
        return nil
    }

    static func test_lockedVisibility() -> String? {
        let entries = SpotlightIndex.entries(from: sources(), enabled: Set(SpotlightEntry.Kind.allCases))
        guard entries.contains(where: { !$0.detail.isEmpty }) else { return "the fixture has no previews, so this is vacuous" }
        let titles = SpotlightIndex.visible(entries, locked: true, lockedMode: .titlesOnly)
        guard titles.count == entries.count, titles.allSatisfy({ $0.detail.isEmpty && $0.keywords.isEmpty }) else {
            return "titles-only kept a preview"
        }
        guard SpotlightIndex.visible(entries, locked: true, lockedMode: .nothing).isEmpty else { return "Nothing kept items" }
        guard SpotlightIndex.visible(entries, locked: false, lockedMode: .nothing) == entries else { return "unlocked lost items" }
        return nil
    }

    static func makeIndexer(_ sink: RecordingSink, ledger: MemoryLedger = MemoryLedger()) -> SpotlightIndexer {
        let all = sources()
        var memory = all
        memory.pages = []
        memory.runbooks = []
        let indexer = SpotlightIndexer(sink: sink, ledgerStore: ledger, inMemory: { memory },
                                       onDisk: { (all.pages, all.runbooks) })
        // FR5-S-02: these cases are about the lock and the ledger, so the app
        // is in front, where the password does not strip previews.
        indexer.isActive = { true }
        return indexer
    }

    /// An indexer over stores a case can change, counting the disk reads.
    final class Fixture {
        var sources = SpotlightIndexSelfTest.sources()
        /// Counted off main, where `onDisk` runs, and read on main.
        private let readLock = NSLock()
        private var reads = 0
        var diskReads: Int { readLock.withLock { reads } }
        func countRead() { readLock.withLock { reads += 1 } }
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        /// FR5-S-02: in front, with no password, unless a case says otherwise.
        var active = true
        var passwordRequired = false
        let sink = RecordingSink()
        let ledger: MemoryLedger
        let indexer: SpotlightIndexer

        init(ledger: MemoryLedger = MemoryLedger()) {
            self.ledger = ledger
            weak var box: Fixture?
            indexer = SpotlightIndexer(sink: sink, ledgerStore: ledger,
                                       inMemory: { box?.memorySources ?? SpotlightIndex.Sources() },
                                       onDisk: {
                                           box?.countRead()
                                           // The pages and runbooks are fixed in this suite, so reading
                                           // them off main reads values nothing writes.
                                           let all = SpotlightIndexSelfTest.sources()
                                           return (all.pages, all.runbooks)
                                       })
            box = self
            indexer.isLocked = { false }
            indexer.isActive = { [unowned self] in self.active }
            indexer.passwordRequired = { [unowned self] in self.passwordRequired }
            indexer.now = { [unowned self] in self.clock }
        }

        var memorySources: SpotlightIndex.Sources {
            var memory = sources
            memory.pages = []
            memory.runbooks = []
            return memory
        }

        var expected: [SpotlightEntry] {
            SpotlightIndex.entries(from: sources, enabled: Set(SpotlightEntry.Kind.allCases))
                .sorted { $0.identifier < $1.identifier }
        }
    }

    static func unlockedDefaults() {
        AppSettings.shared.spotlightEnabled = true
        AppSettings.shared.spotlightDisabledKinds = []
        AppSettings.shared.spotlightLockedMode = .titlesOnly
    }

    static func rebuild(_ indexer: SpotlightIndexer) {
        var finished = false
        indexer.rebuild { finished = true }
        let deadline = Date().addingTimeInterval(5)
        while !finished, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    static func test_indexerWrites() -> String? {
        AppSettings.shared.spotlightEnabled = true
        AppSettings.shared.spotlightDisabledKinds = []
        AppSettings.shared.spotlightLockedMode = .titlesOnly
        let sink = RecordingSink()
        let indexer = makeIndexer(sink)
        var locked = false
        indexer.isLocked = { locked }
        rebuild(indexer)
        guard sink.items.count == 4, sink.contents.contains(where: { !$0.detail.isEmpty }) else {
            return "unlocked should index all four entries with previews: \(sink.contents)"
        }
        locked = true
        rebuild(indexer)
        guard sink.items.count == 4, sink.contents.allSatisfy({ $0.detail.isEmpty && $0.keywords.isEmpty }) else {
            return "locked should leave titles only in the index: \(sink.contents)"
        }
        AppSettings.shared.spotlightLockedMode = .nothing
        rebuild(indexer)
        guard sink.items.isEmpty, sink.removals == 1 else { return "Nothing should empty the index" }
        AppSettings.shared.spotlightEnabled = false
        locked = false
        rebuild(indexer)
        guard sink.items.isEmpty else { return "turned off should empty the index" }
        AppSettings.shared.spotlightEnabled = true
        rebuild(indexer)
        guard sink.items.count == 4, sink.contents.contains(where: { !$0.detail.isEmpty }) else {
            return "turned back on should index everything again: \(sink.contents)"
        }
        return nil
    }

    static func test_lockedOpen() -> String? {
        let sink = RecordingSink()
        let indexer = makeIndexer(sink)
        AppSettings.shared.spotlightEnabled = true
        AppSettings.shared.spotlightLockedMode = .titlesOnly
        rebuild(indexer)
        var opened: [String] = []
        var lockText: String?
        indexer.open = { kind, id in opened.append("\(kind.rawValue):\(id)") }
        indexer.showPendingOnLock = { lockText = $0 }
        guard let task = indexer.lastEntries.first(where: { $0.kind == .task }) else { return "no task entry" }
        AppLockGate.shared.setLocked(true)
        indexer.handle(identifier: task.identifier)
        guard opened.isEmpty else { return "a result opened while locked" }
        guard lockText == "Unlock to open \u{201C}Renew the staging TLS certificate\u{201D}. Spotlight showed the title only." else {
            return "the lock screen said \(lockText ?? "nothing")"
        }
        AppLockGate.shared.setLocked(false)
        indexer.openPendingIfUnlocked()
        guard opened == [task.identifier] else { return "after unlock it opened \(opened)" }
        indexer.openPendingIfUnlocked()
        return opened.count == 1 ? nil : "the pending open ran twice"
    }

    // MARK: FR5-PF-01

    /// The report's case: twenty app switches in an hour, nothing changed.
    /// Before the fix each one deleted all six domains and wrote every item.
    static func test_unchangedRebuildWritesNothing() -> String? {
        unlockedDefaults()
        let f = Fixture()
        rebuild(f.indexer)
        guard f.sink.calls == ["reset"], f.sink.contents == f.expected else {
            return "the first rebuild with no ledger should reset the index once: \(f.sink.calls)"
        }
        for _ in 0..<20 {
            f.clock += 180
            rebuild(f.indexer)
        }
        guard f.sink.calls == ["reset"] else {
            return "20 unchanged rebuilds sent \(f.sink.calls.count - 1) more writes: \(f.sink.calls.suffix(4))"
        }
        guard f.indexer.lastEntries.count == f.expected.count, f.indexer.lastUpdatedAt != nil else {
            return "an unchanged rebuild should still report what is indexed"
        }
        return nil
    }

    static func test_changesByIdentifier() -> String? {
        unlockedDefaults()
        let f = Fixture()
        rebuild(f.indexer)
        guard let taskIndex = f.sources.tasks.firstIndex(where: { $0.status != .completed }) else { return "fixture: no open task" }
        f.sources.tasks[taskIndex].title = "Renew the production TLS certificate"
        f.clock += 120
        rebuild(f.indexer)
        guard f.sink.calls == ["reset", "update"], f.sink.upserted == 1, f.sink.deleted == 0 else {
            return "a renamed task should be one write by identifier: \(f.sink.calls), \(f.sink.upserted) written, \(f.sink.deleted) deleted"
        }
        f.sources.stickies = []
        f.clock += 120
        rebuild(f.indexer)
        guard f.sink.calls.last == "update", f.sink.upserted == 1, f.sink.deleted == 1 else {
            return "a removed sticky should be one delete by identifier: \(f.sink.calls), \(f.sink.upserted) written, \(f.sink.deleted) deleted"
        }
        guard f.sink.resets == 1, f.sink.removals == 0 else {
            return "the index was emptied on the way: \(f.sink.calls)"
        }
        guard f.sink.contents == f.expected else {
            return "the index holds \(f.sink.contents.map(\.title)), want \(f.expected.map(\.title))"
        }
        return nil
    }

    static func test_ledgerAcrossRelaunch() -> String? {
        unlockedDefaults()
        let ledger = MemoryLedger()
        let first = Fixture(ledger: ledger)
        rebuild(first.indexer)
        guard ledger.stored.fullWriteAt != nil, ledger.stored.hashes.count == first.expected.count else {
            return "the ledger was not written: \(ledger.stored)"
        }
        // A relaunch: a new indexer over the same stores and the same ledger.
        // `sources()` mints new task ids, so the relaunch reads the same
        // stores the first launch did.
        let second = Fixture(ledger: ledger)
        second.sources = first.sources
        second.clock = first.clock + 600
        rebuild(second.indexer)
        guard second.sink.calls.isEmpty else {
            return "a relaunch with nothing changed wrote \(second.sink.calls)"
        }
        // A lost ledger: nobody knows what the index holds, so it is reset once.
        ledger.stored = SpotlightLedger()
        let third = Fixture(ledger: ledger)
        third.sources = first.sources
        rebuild(third.indexer)
        rebuild(third.indexer)
        return third.sink.calls == ["reset"] ? nil : "a lost ledger should reset the index once: \(third.sink.calls)"
    }

    static func test_refusedWriteResets() -> String? {
        unlockedDefaults()
        let f = Fixture()
        rebuild(f.indexer)
        f.sources.tasks[0].title = "Something new"
        f.sink.failNextUpdate = true
        rebuild(f.indexer)
        guard f.ledger.stored.fullWriteAt == nil else {
            return "a refused write left the ledger trusting hashes for items that never arrived"
        }
        rebuild(f.indexer)
        guard f.sink.calls == ["reset", "update", "reset"], f.sink.contents == f.expected else {
            return "after a refused write the next rebuild should reset: \(f.sink.calls)"
        }
        return nil
    }

    static func test_dailyRefresh() -> String? {
        unlockedDefaults()
        let f = Fixture()
        rebuild(f.indexer)
        f.clock += SpotlightIndex.fullRefreshInterval - 60
        rebuild(f.indexer)
        guard f.sink.calls == ["reset"] else { return "refreshed before a day was up: \(f.sink.calls)" }
        f.clock += 120
        rebuild(f.indexer)
        guard f.sink.calls == ["reset", "update"], f.sink.upserted == f.expected.count, f.sink.deleted == 0 else {
            return "a day later every item should be written again, without emptying: \(f.sink.calls), \(f.sink.upserted)"
        }
        f.clock += 60
        rebuild(f.indexer)
        return f.sink.calls.count == 2 ? nil : "the refresh did not restart the day: \(f.sink.calls)"
    }

    static func test_onceAMinute() -> String? {
        unlockedDefaults()
        let f = Fixture()
        rebuild(f.indexer)
        guard f.diskReads == 1 else { return "fixture: \(f.diskReads) disk reads for one rebuild" }
        // Twenty app switches inside the minute.
        for _ in 0..<20 {
            f.clock += 2
            f.indexer.requestRebuild()
        }
        pump(0.2)
        guard f.diskReads == 1 else { return "\(f.diskReads - 1) background rebuilds ran inside the minute" }
        guard f.indexer.debugHasDeferredRebuild else { return "the requests inside the minute were dropped, not deferred" }
        // Once the minute is up a request runs at once, and the deferred one
        // is folded into it.
        f.clock += SpotlightIndexer.minimumRebuildInterval
        var finished = false
        f.indexer.requestRebuild()
        f.indexer.observe { finished = true }
        let deadline = Date().addingTimeInterval(5)
        while !finished, Date() < deadline { pump(0.01) }
        guard f.diskReads == 2, !f.indexer.debugHasDeferredRebuild else {
            return "after the minute: \(f.diskReads) disk reads, deferred \(f.indexer.debugHasDeferredRebuild)"
        }
        // A lock change does not wait.
        f.clock += 1
        rebuild(f.indexer)
        return f.diskReads == 3 ? nil : "a direct rebuild waited for the minute"
    }

    static func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    static func test_plan() -> String? {
        let entries = SpotlightIndex.entries(from: sources(), enabled: Set(SpotlightEntry.Kind.allCases))
        guard entries.count >= 3 else { return "fixture: \(entries.count) entries" }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        // The digest is stable and sees every field.
        var moved = entries[0]
        moved.title += "x"
        guard entries[0].digest == entries[0].digest, moved.digest != entries[0].digest,
              entries[0].titleOnly.digest != entries[0].digest else { return "the digest misses a change" }
        var split = entries[0]
        split.title = "ab"
        split.detail = "c"
        var joined = split
        joined.title = "a"
        joined.detail = "bc"
        guard split.digest != joined.digest else { return "the digest confuses text moved between fields" }
        guard case (.reset(let all), let first) = SpotlightIndex.plan(visible: entries, ledger: SpotlightLedger(), now: now),
              all == entries, first.hashes.count == entries.count, first.fullWriteAt == now else {
            return "an unknown ledger should reset"
        }
        guard case (.nothing, _) = SpotlightIndex.plan(visible: entries, ledger: first, now: now + 60) else {
            return "an unchanged set should write nothing"
        }
        guard case (.removeAll, let empty) = SpotlightIndex.plan(visible: [], ledger: first, now: now),
              case (.nothing, _) = SpotlightIndex.plan(visible: [], ledger: empty, now: now) else {
            return "an empty set should empty the index once"
        }
        guard case (.removeAll, _) = SpotlightIndex.plan(visible: [], ledger: SpotlightLedger(), now: now) else {
            return "an empty set over an unknown ledger should still empty the index"
        }
        // A ledger written before this field existed still decodes.
        guard let old = try? JSONDecoder().decode(SpotlightLedger.self, from: Data("{}".utf8)), old.fullWriteAt == nil else {
            return "an empty ledger file did not decode as unknown"
        }
        return nil
    }

    // MARK: FR5-S-02

    static var hasPreviews: (RecordingSink) -> Bool = { sink in sink.contents.contains { !$0.detail.isEmpty } }
    static var titlesOnly: (RecordingSink) -> Bool = { sink in
        !sink.items.isEmpty && sink.contents.allSatisfy { $0.detail.isEmpty && $0.keywords.isEmpty }
    }

    static func test_restingForm() -> String? {
        guard !SpotlightIndex.showsLockedForm(locked: false, passwordRequired: true, active: true),
              SpotlightIndex.showsLockedForm(locked: false, passwordRequired: true, active: false),
              SpotlightIndex.showsLockedForm(locked: true, passwordRequired: false, active: true),
              !SpotlightIndex.showsLockedForm(locked: false, passwordRequired: false, active: false) else {
            return "the rule is wrong"
        }
        unlockedDefaults()
        let f = Fixture()
        guard f.expected.contains(where: { !$0.detail.isEmpty }) else { return "the fixture has no previews, so this is vacuous" }
        // The report's case: unlocked, with a password, and in the background.
        f.passwordRequired = true
        f.active = false
        rebuild(f.indexer)
        guard titlesOnly(f.sink) else { return "unlocked in the background, a preview was indexed: \(f.sink.contents)" }
        f.active = true
        f.clock += 120
        rebuild(f.indexer)
        guard hasPreviews(f.sink), f.sink.contents == f.expected else { return "in front, the previews did not come back" }
        // Without a password, the background keeps everything, as before.
        f.passwordRequired = false
        f.active = false
        f.clock += 120
        rebuild(f.indexer)
        return f.sink.contents == f.expected ? nil : "with no password, the background stripped previews"
    }

    static func test_backgroundStripsAtOnce() -> String? {
        unlockedDefaults()
        let f = Fixture()
        f.passwordRequired = true
        rebuild(f.indexer)
        guard hasPreviews(f.sink), f.diskReads == 1 else { return "fixture: \(f.diskReads) reads, previews \(hasPreviews(f.sink))" }
        // Inside the minute, so the ordinary background rebuild is deferred.
        f.clock += 5
        f.active = false
        f.indexer.appDidResignActive()
        pump(0.2)
        guard titlesOnly(f.sink) else { return "going to the background left previews in the index: \(f.sink.contents)" }
        guard f.diskReads == 1 else { return "the strip read the stores \(f.diskReads - 1) times" }
        guard f.ledger.stored.hashes == Dictionary(uniqueKeysWithValues: f.expected.map { ($0.identifier, $0.titleOnly.digest) }) else {
            return "the ledger does not say the index holds titles"
        }
        // A second switch away writes nothing more.
        let updates = f.sink.updates
        f.indexer.appDidResignActive()
        pump(0.2)
        guard f.sink.updates == updates else { return "a second strip wrote again" }
        // Back in front, the previews return once the minute is up.
        f.active = true
        f.indexer.appDidBecomeActive()
        f.clock += SpotlightIndexer.minimumRebuildInterval
        f.indexer.requestRebuild()
        let deadline = Date().addingTimeInterval(5)
        while !hasPreviews(f.sink), Date() < deadline { pump(0.02) }
        guard f.sink.contents == f.expected else { return "back in front, the previews did not come back" }
        // Without a password, going to the background strips nothing.
        f.passwordRequired = false
        f.clock += 5
        f.active = false
        f.indexer.appDidResignActive()
        pump(0.2)
        return f.sink.contents == f.expected ? nil : "with no password, the background stripped previews"
    }

    static func test_quitLeavesLockedForm() -> String? {
        unlockedDefaults()
        let f = Fixture()
        f.passwordRequired = true
        rebuild(f.indexer)
        guard hasPreviews(f.sink) else { return "fixture: no previews before quit" }
        // Not armed: a suite or a tour never writes the index at quit.
        let calls = f.sink.calls
        f.indexer.flushForTermination(deadline: Date().addingTimeInterval(1))
        guard f.sink.calls == calls else { return "an indexer that was never started wrote at quit" }
        f.indexer.debugArm()
        // Quit from the front, still unlocked: the case nothing covered.
        f.indexer.flushForTermination(deadline: Date().addingTimeInterval(SpotlightIndexer.terminateBudget))
        guard titlesOnly(f.sink) else { return "after quit the index still holds previews: \(f.sink.contents)" }
        guard f.ledger.stored.hashes.values.sorted() == f.expected.map(\.titleOnly.digest).sorted() else {
            return "the ledger was not saved with the locked form, so the next launch would not restore previews"
        }
        // "Nothing" while locked: quit empties the index.
        AppSettings.shared.spotlightLockedMode = .nothing
        defer { AppSettings.shared.spotlightLockedMode = .titlesOnly }
        f.clock += 120
        rebuild(f.indexer)
        f.indexer.flushForTermination(deadline: Date().addingTimeInterval(SpotlightIndexer.terminateBudget))
        guard f.sink.items.isEmpty else { return "under Nothing, quit left \(f.sink.items.count) items" }
        // Without a password, quit leaves the index as it was.
        AppSettings.shared.spotlightLockedMode = .titlesOnly
        f.passwordRequired = false
        f.clock += 120
        rebuild(f.indexer)
        let before = f.sink.contents
        f.indexer.flushForTermination(deadline: Date().addingTimeInterval(SpotlightIndexer.terminateBudget))
        return f.sink.contents == before && hasPreviews(f.sink) ? nil : "with no password, quit changed the index"
    }

    static func test_writesOneAtATime() -> String? {
        unlockedDefaults()
        let f = Fixture()
        f.passwordRequired = true
        rebuild(f.indexer)
        guard hasPreviews(f.sink) else { return "fixture: no previews" }
        // A change in front, whose write is still with the index...
        f.sources.tasks[0].description = "Edge proxies done. The bastion is next."
        f.sink.holdUpdates = true
        f.clock += 120
        var first = false
        f.indexer.rebuild { first = true }
        let deadline = Date().addingTimeInterval(5)
        while f.sink.heldCount == 0, Date() < deadline { pump(0.02) }
        guard f.sink.heldCount == 1, !first else { return "fixture: the first write was not held (\(f.sink.heldCount))" }
        // ...when the app goes to the background.
        f.active = false
        var stripped = false
        f.indexer.stripPreviews { stripped = true }
        pump(0.1)
        guard f.sink.heldCount == 1 else { return "the strip went to the index while another write was still there" }
        f.sink.releaseHeld()
        while !(first && stripped), Date() < deadline {
            f.sink.releaseHeld()
            pump(0.02)
        }
        f.sink.holdUpdates = false
        guard first, stripped else { return "a write never finished (first \(first), strip \(stripped))" }
        return titlesOnly(f.sink) ? nil : "the full write landed after the strip: \(f.sink.contents)"
    }

    static func test_sourceGuards() -> String? {
        guard let dir = SelfTestSources.appSourceDirectory() else { print("[spotlight] SKIP guards"); return nil }
        func read(_ name: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        let index = read("SpotlightIndex.swift")
        let code = index.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        for banned in ["CredentialVault", "VaultSource", "ClipboardHistory", "KeychainKeyStore"] where code.contains(banned) {
            return "SpotlightIndex.swift reaches \(banned)"
        }
        // FR5-PF-01: the two non-urgent triggers go through the once-a-minute
        // limit, and the lock change does not.
        // FR5-S-02: the background goes through `appDidResignActive`, which
        // strips at once when a password is required and then asks for the
        // limited rebuild.
        guard code.contains("didResignActiveNotification, object: nil,\n                                               queue: .main) { [weak self] _ in self?.appDidResignActive() }"),
              code.contains("if passwordRequired() { stripPreviews() }\n        requestRebuild()"),
              code.contains("guard NSApp.isActive else { return }\n            self?.requestRebuild()"),
              code.contains("AppLockGate.shared.observe { [weak self] _ in self?.rebuild() }") else {
            return "the background, timer or lock trigger is no longer wired as FR5-PF-01 left it"
        }
        let delegate = read("AppComposition.swift")
        guard delegate.contains("CSSearchableItemActionType"), delegate.contains("spotlightIndexer.handle(identifier:"),
              delegate.contains("spotlightIndexer.start()") else {
            return "the app delegate no longer answers Spotlight's activity or starts the indexer"
        }
        // FR5-S-02: quit writes the locked form, inside applicationWillTerminate.
        guard let terminate = delegate.range(of: "func applicationWillTerminate"),
              let flush = delegate.range(of: "spotlightIndexer.flushForTermination(deadline:"),
              terminate.lowerBound < flush.lowerBound,
              delegate[terminate.lowerBound..<flush.lowerBound].components(separatedBy: "\n    func ").count == 1 else {
            return "applicationWillTerminate no longer leaves Spotlight in its locked form"
        }
        return nil
    }
}

#endif
