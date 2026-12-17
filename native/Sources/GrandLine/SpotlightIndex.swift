// Grand Line - native macOS app.
//
// F-04 of full review 4: find anything from Spotlight.
//
// Tasks and follow-ups, Notebook pages, saved links, sticky notes and
// runbooks are written to the system's Core Spotlight index, so they show up
// in Spotlight from anywhere on the Mac. Pressing Return opens Grand Line on
// that item through the same navigator calls ⌘K uses.
//
// **What is never indexed.** Nothing from the vault, Automic Vault or the
// clipboard history is ever handed to this file: `SpotlightIndex.entries`
// takes the five stores above and nothing else, and a source guard in the
// self-test holds that line.
//
// **While the app is locked** (the captain's product call, recommended
// option): Spotlight keeps the items but shows titles only. On lock the index
// is rewritten with every description, keyword and preview stripped, and on
// unlock the full entries go back. The other choice in Settings, "Nothing",
// removes every item on lock and adds them back on unlock. Opening a result
// while locked shows the lock screen with what is waiting to open, and opens
// it after the unlock (GL-09: `AppLockedSurface.spotlightResult`).
//
// **At rest** (FR5-S-02 of full review 5). With "Require a password to open
// Grand Line" on, the locked form is also what the index holds whenever the
// app is not in front: full previews are written only while it is unlocked
// and active, and stripped as soon as it goes to the background. A quit
// writes the locked form too, inside the app's bounded shutdown. A crash
// cannot run that, which is why the background is the default: the window
// in which previews sit in the index is the time the app is in front.
// Without a password nothing changes - there is no lock to keep a promise
// for.
//
// **When it is rebuilt.** On launch, when the app goes to the background
// (which is when someone reaches for Spotlight), on every lock change, and
// every five minutes while the app is active. Not on every keystroke in a
// store: Spotlight only needs to be right by the time someone searches.
//
// **What a rebuild writes** (FR5-PF-01 of full review 5). A rebuild used to
// delete all six domains and write every item again, on every app switch,
// and the index was briefly empty at the moment someone reached for
// Spotlight. Now each entry is hashed, and the hashes of what was last
// written are kept in a small ledger file beside the stores. A rebuild
// writes only the entries whose hash changed, by identifier, and deletes
// only the identifiers that went away, so the index is never empty on the
// way. Nothing changed means nothing is written. Two things still replace
// everything: a missing or unreadable ledger (nobody knows what the index
// holds, so it is reset once), and a refresh once a day, which keeps every
// item ahead of its seven-day expiry date. The background and timer
// triggers run at most once a minute. A lock change and a Settings change
// still rebuild at once, because what Spotlight may show while locked is a
// privacy decision and must not wait.

import AppKit
import CoreSpotlight
import CryptoKit
import UniformTypeIdentifiers

// MARK: - Entries

struct SpotlightEntry: Equatable {

    enum Kind: String, CaseIterable {
        case task, followUp, note, link, sticky, runbook

        /// The domain each kind is indexed under, so Settings can remove one
        /// kind without touching the rest.
        var domain: String { "com.manjesh.grandline.\(rawValue)" }

        var displayName: String {
            switch self {
            case .task: return "Task"
            case .followUp: return "Follow-up"
            case .note: return "Note"
            case .link: return "Reading list"
            case .sticky: return "Sticky note"
            case .runbook: return "Runbook"
            }
        }
    }

    var kind: Kind
    /// The record's own id in its store.
    var recordID: String
    var title: String
    /// The preview line Spotlight shows under the title. Stripped while
    /// locked.
    var detail: String
    var keywords: [String]

    /// `task:<id>`: the Spotlight unique identifier, and what an open parses.
    var identifier: String { "\(kind.rawValue):\(recordID)" }

    /// FR5-PF-01: a stable hash of everything the index is handed for this
    /// entry. Stable across launches, unlike `Hasher`, because the ledger
    /// that compares it is a file. Each field is length-prefixed, so moving
    /// text from one field to the next changes the hash.
    var digest: String {
        var hash = SHA256()
        for field in [kind.rawValue, recordID, title, detail] + keywords {
            let bytes = Array(field.utf8)
            hash.update(data: Data("\(bytes.count):".utf8))
            hash.update(data: Data(bytes))
        }
        hash.update(data: Data("#\(keywords.count)".utf8))
        return hash.finalize().prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// This entry as it may be shown while the app is locked: the title, and
    /// nothing a preview could show.
    var titleOnly: SpotlightEntry {
        SpotlightEntry(kind: kind, recordID: recordID, title: title, detail: "", keywords: [])
    }

    static func parse(identifier: String) -> (kind: Kind, recordID: String)? {
        guard let colon = identifier.firstIndex(of: ":"),
              let kind = Kind(rawValue: String(identifier[..<colon])) else { return nil }
        let id = String(identifier[identifier.index(after: colon)...])
        return id.isEmpty ? nil : (kind, id)
    }
}

/// What may be in the index, built from the five stores and nothing else.
enum SpotlightIndex {

    struct Sources {
        var tasks: [ShiftTask] = []
        var followUps: [ShiftFollowUp] = []
        var projects: [ShiftProject] = []
        var pages: [NotebookPage] = []
        var links: [ReadingLink] = []
        var stickies: [StickyNote] = []
        var runbooks: [DocsRunbook] = []
    }

    static let previewLength = 220

    static func entries(from sources: Sources, enabled: Set<SpotlightEntry.Kind>) -> [SpotlightEntry] {
        var out: [SpotlightEntry] = []
        let projectNames = Dictionary(sources.projects.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        if enabled.contains(.task) {
            for task in sources.tasks where task.status != .completed && task.status != .cancelled {
                var lines: [String] = []
                if let project = task.projectID.flatMap({ projectNames[$0] }) { lines.append(project) }
                if let due = task.dueDate { lines.append("Due \(due)") }
                if task.priority == .high { lines.append("High priority") }
                if !task.subtasks.isEmpty {
                    lines.append("Checklist \(task.subtasks.filter(\.done).count) of \(task.subtasks.count) done")
                }
                let notes = [task.description, task.notes ?? ""].first { !$0.isEmpty } ?? ""
                if !notes.isEmpty { lines.append(preview(notes)) }
                out.append(SpotlightEntry(kind: .task, recordID: task.id, title: task.title,
                                          detail: lines.joined(separator: " \u{00B7} "), keywords: task.tags))
            }
        }
        if enabled.contains(.followUp) {
            for followUp in sources.followUps where followUp.status != .done {
                out.append(SpotlightEntry(kind: .followUp, recordID: followUp.id, title: followUp.title,
                                          detail: preview(followUp.notes ?? ""), keywords: []))
            }
        }
        if enabled.contains(.note) {
            for page in sources.pages {
                let folder = page.folder.isEmpty ? "" : NotebookStore.humanise(lastComponentOf: page.folder) + " \u{203A} "
                out.append(SpotlightEntry(kind: .note, recordID: page.id, title: folder + page.title,
                                          detail: preview(page.content), keywords: []))
            }
        }
        if enabled.contains(.link) {
            for link in sources.links {
                let detail = [link.host, link.summary].filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
                out.append(SpotlightEntry(kind: .link, recordID: link.id, title: link.displayTitle,
                                          detail: preview(detail), keywords: link.tags + [link.host]))
            }
        }
        if enabled.contains(.sticky) {
            for note in sources.stickies {
                out.append(SpotlightEntry(kind: .sticky, recordID: note.id,
                                          title: UnifiedSearchStickyNoteProvider.displayTitle(for: note),
                                          detail: preview(note.text), keywords: []))
            }
        }
        if enabled.contains(.runbook) {
            for runbook in sources.runbooks {
                out.append(SpotlightEntry(kind: .runbook, recordID: runbook.id, title: runbook.title,
                                          detail: preview(runbook.content), keywords: []))
            }
        }
        return out.filter { !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// One line, bounded, no Markdown fences.
    static func preview(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "```", with: " ")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return flat.count > previewLength ? String(flat.prefix(previewLength - 1)) + "\u{2026}" : flat
    }

    /// FR5-S-02: whether the index should hold the locked form now. Locked,
    /// always. With a password required, also whenever the app is not in
    /// front, so a preview is never left behind in the background, after a
    /// quit or after a crash.
    static func showsLockedForm(locked: Bool, passwordRequired: Bool, active: Bool) -> Bool {
        locked || (passwordRequired && !active)
    }

    /// What the index holds for `entries` under the current lock state and
    /// the "while locked" choice: everything, titles only, or nothing.
    static func visible(_ entries: [SpotlightEntry], locked: Bool, lockedMode: LockedMode) -> [SpotlightEntry] {
        guard locked else { return entries }
        switch lockedMode {
        case .titlesOnly: return entries.map(\.titleOnly)
        case .nothing: return []
        }
    }

    enum LockedMode: String, CaseIterable {
        case titlesOnly
        case nothing

        var title: String { self == .titlesOnly ? "Titles only" : "Nothing" }
    }
}

// MARK: - What was last written

/// FR5-PF-01: what this app last wrote to the index, by identifier, and when
/// everything was last written. `fullWriteAt == nil` means nobody knows what
/// the index holds (first launch with this ledger, or the file was lost), and
/// the next write resets the whole index once.
struct SpotlightLedger: Codable, Equatable {
    var hashes: [String: String] = [:]
    var fullWriteAt: Date?

    init(hashes: [String: String] = [:], fullWriteAt: Date? = nil) {
        self.hashes = hashes
        self.fullWriteAt = fullWriteAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hashes = try c.decodeIfPresent([String: String].self, forKey: .hashes) ?? [:]
        fullWriteAt = try c.decodeIfPresent(Date.self, forKey: .fullWriteAt)
    }
}

/// What one rebuild sends to the index.
enum SpotlightWrite: Equatable {
    /// Nothing changed since the last write.
    case nothing
    /// Delete every domain, then write these. Only when the ledger is unknown.
    case reset([SpotlightEntry])
    /// Write these by identifier and delete those identifiers. The index is
    /// never empty on the way.
    case update(upserts: [SpotlightEntry], deletions: [String])
    /// Empty the index: Spotlight is off, or "Nothing" while locked.
    case removeAll
}

extension SpotlightIndex {

    /// Every item expires seven days after it was written, so everything is
    /// written again at least this often, changed or not.
    static let fullRefreshInterval: TimeInterval = 86_400

    /// FR5-PF-01: what to send, given what is visible now and what was last
    /// written. Pure, so the self-test can pin every branch.
    static func plan(visible: [SpotlightEntry], ledger: SpotlightLedger, now: Date)
        -> (write: SpotlightWrite, ledger: SpotlightLedger) {
        guard !visible.isEmpty else {
            if ledger.fullWriteAt != nil, ledger.hashes.isEmpty { return (.nothing, ledger) }
            return (.removeAll, SpotlightLedger(hashes: [:], fullWriteAt: now))
        }
        var hashes: [String: String] = [:]
        for entry in visible { hashes[entry.identifier] = entry.digest }
        let next = SpotlightLedger(hashes: hashes, fullWriteAt: now)
        guard let fullWriteAt = ledger.fullWriteAt else { return (.reset(visible), next) }
        let deletions = ledger.hashes.keys.filter { hashes[$0] == nil }.sorted()
        if now.timeIntervalSince(fullWriteAt) >= fullRefreshInterval {
            return (.update(upserts: visible, deletions: deletions), next)
        }
        let upserts = visible.filter { ledger.hashes[$0.identifier] != hashes[$0.identifier] }
        guard !upserts.isEmpty || !deletions.isEmpty else { return (.nothing, ledger) }
        return (.update(upserts: upserts, deletions: deletions),
                SpotlightLedger(hashes: hashes, fullWriteAt: fullWriteAt))
    }
}

/// Where the ledger is kept. The real one is a file; a self-test passes one
/// in memory.
protocol SpotlightLedgerStore: AnyObject {
    func load() -> SpotlightLedger
    func save(_ ledger: SpotlightLedger)
}

/// `spotlight-ledger.json` under the data root. It is a cache of what was
/// written, not the captain's data: losing it costs one full rewrite of the
/// index, so an unreadable file is read as "unknown" rather than reported,
/// and a failed write is logged rather than raised as a persistence alert.
final class SpotlightLedgerFile: SpotlightLedgerStore {

    let url: URL

    init(url: URL = AppPaths.dataRoot().appendingPathComponent("spotlight-ledger.json")) {
        self.url = url
    }

    func load() -> SpotlightLedger {
        guard let data = try? Data(contentsOf: url) else { return SpotlightLedger() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(SpotlightLedger.self, from: data)
        } catch {
            AppLog.ui.error("spotlight: the ledger did not decode, so the index is reset once - \(error.localizedDescription, privacy: .public)")
            return SpotlightLedger()
        }
    }

    func save(_ ledger: SpotlightLedger) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try AtomicWrite.data(encoder.encode(ledger), to: url)
        } catch {
            AppLog.ui.error("spotlight: the ledger was not written, so the next launch resets the index - \(error.localizedDescription, privacy: .public)")
        }
    }
}

// MARK: - Where it is written

/// The index the entries go to. The real one is Core Spotlight; a self-test
/// passes a recorder.
protocol SpotlightSink: AnyObject {
    /// Empties every domain, then writes `entries`. Only for an index whose
    /// contents nobody knows.
    /// `completion` says whether the index took every write.
    func replace(with entries: [SpotlightEntry], completion: @escaping (Bool) -> Void)
    /// FR5-PF-01: writes `upserts` by identifier, replacing an item with the
    /// same identifier, and deletes `deletions`. Never empties the index.
    func update(upserts: [SpotlightEntry], deletions: [String], completion: @escaping (Bool) -> Void)
    func removeAll(completion: @escaping () -> Void)
}

final class CoreSpotlightSink: SpotlightSink {

    private let index = CSSearchableIndex.default()

    private static func items(_ entries: [SpotlightEntry]) -> [CSSearchableItem] {
        entries.map { entry -> CSSearchableItem in
            let attributes = CSSearchableItemAttributeSet(contentType: .text)
            attributes.title = entry.title
            attributes.displayName = entry.title
            if !entry.detail.isEmpty { attributes.contentDescription = entry.detail }
            attributes.keywords = entry.keywords.isEmpty ? nil : entry.keywords
            attributes.kind = "Grand Line \u{00B7} \(entry.kind.displayName)"
            let item = CSSearchableItem(uniqueIdentifier: entry.identifier, domainIdentifier: entry.kind.domain,
                                        attributeSet: attributes)
            // Expires seven days after it was written. An unchanged item is
            // written again by the daily refresh (`fullRefreshInterval`), so
            // the date only matters for an index the app stops rebuilding.
            item.expirationDate = Date().addingTimeInterval(7 * 86_400)
            return item
        }
    }

    func replace(with entries: [SpotlightEntry], completion: @escaping (Bool) -> Void) {
        let items = Self.items(entries)
        // Delete first, so an item removed from a store goes from Spotlight too.
        index.deleteSearchableItems(withDomainIdentifiers: SpotlightEntry.Kind.allCases.map(\.domain)) { [index] deleteError in
            guard !items.isEmpty else { DispatchQueue.main.async { completion(deleteError == nil) }; return }
            index.indexSearchableItems(items) { error in
                if let error { AppLog.ui.error("spotlight: indexing failed - \(error.localizedDescription, privacy: .public)") }
                DispatchQueue.main.async { completion(deleteError == nil && error == nil) }
            }
        }
    }

    func update(upserts: [SpotlightEntry], deletions: [String], completion: @escaping (Bool) -> Void) {
        let items = Self.items(upserts)
        // Write first, then delete what went away: an item that changed is
        // replaced in place by its identifier, so nothing is missing between
        // the two calls.
        let deleteGone: (Bool) -> Void = { [index] wrote in
            guard !deletions.isEmpty else { DispatchQueue.main.async { completion(wrote) }; return }
            index.deleteSearchableItems(withIdentifiers: deletions) { error in
                if let error { AppLog.ui.error("spotlight: removing items failed - \(error.localizedDescription, privacy: .public)") }
                DispatchQueue.main.async { completion(wrote && error == nil) }
            }
        }
        guard !items.isEmpty else { deleteGone(true); return }
        index.indexSearchableItems(items) { error in
            if let error { AppLog.ui.error("spotlight: indexing failed - \(error.localizedDescription, privacy: .public)") }
            deleteGone(error == nil)
        }
    }

    func removeAll(completion: @escaping () -> Void) {
        index.deleteSearchableItems(withDomainIdentifiers: SpotlightEntry.Kind.allCases.map(\.domain)) { _ in
            DispatchQueue.main.async(execute: completion)
        }
    }
}

// MARK: - The indexer

final class SpotlightIndexer {

    let sink: SpotlightSink
    /// FR5-PF-01: what was last written, so a rebuild sends only the change.
    let ledgerStore: SpotlightLedgerStore
    /// Reads the stores. On main for the in-memory ones; `onDisk` (Notebook
    /// pages, runbooks) is read off main.
    var inMemory: () -> SpotlightIndex.Sources
    var onDisk: () -> (pages: [NotebookPage], runbooks: [DocsRunbook])
    var isLocked: () -> Bool = { AppLockGate.shared.isLocked }
    /// FR5-S-02: whether the app lock is on, read the way the lock itself
    /// reads it (an undecided install counts as on). Either mode counts:
    /// the password lock or Google sign-in (`GoogleSignInSetup.lockIsOn`).
    var passwordRequired: () -> Bool = { GoogleSignInSetup.lockIsOn }
    /// FR5-S-02: whether the app is in front. `NSApp` is nil in a headless
    /// suite, which reads as "not in front".
    var isActive: () -> Bool = { NSApp?.isActive ?? false }
    /// Opens a parsed result. Wired to the navigator.
    var open: ((SpotlightEntry.Kind, String) -> Void)?
    /// Shows what is waiting to open on the lock screen.
    var showPendingOnLock: ((String) -> Void)?

    /// The clock the once-a-minute limit and the daily refresh read.
    /// Replaced in a self-test.
    var now: () -> Date = Date.init

    private(set) var lastEntries: [SpotlightEntry] = []
    private(set) var lastWrittenCount = 0
    private(set) var lastUpdatedAt: Date?
    private(set) var pendingOpen: String?
    private var timer: Timer?
    private var generation = 0
    private var observers: [() -> Void] = []
    /// Loaded on the first rebuild, then kept in step with every write.
    private var ledger: SpotlightLedger?
    /// When the last rebuild started, for the once-a-minute limit.
    private var lastRebuildStartedAt: Date?
    /// A background or timer rebuild that arrived inside the minute, waiting
    /// for it to pass.
    private var deferredRebuild: DispatchWorkItem?
    /// FR5-S-02: one write at a time. A strip sent while a full write is
    /// still with the index would otherwise race it, and the full one could
    /// land second. A write asked for meanwhile waits here, and a newer one
    /// replaces it.
    private var writing = false
    private var queuedWrite: (request: WriteRequest, completions: [() -> Void])?
    /// Set by `start()`. A suite or a tour never writes the real index, at
    /// quit or otherwise.
    private var isArmed = false

    /// What one write sends. The visible form is decided when the write
    /// runs, not when it was asked for, so a write that waited uses the lock
    /// and the app's state of the moment it goes out.
    private struct WriteRequest {
        /// Spotlight is off: empty the index.
        var off = false
        /// The entries to write, or nil for what was last written.
        var entries: [SpotlightEntry]?
        /// Write the locked form whatever the app's state: the strip on
        /// going to the background, and the quit.
        var lockedForm = false
    }

    /// FR5-S-02: how long a quit waits for the locked form to reach the
    /// index. Part of the app's bounded shutdown, so it is short.
    static let terminateBudget: TimeInterval = 1.5

    /// FR5-PF-01: the background and timer triggers rebuild at most this
    /// often. Switching apps twenty times in an hour used to be twenty full
    /// rebuilds, each reading every Notebook page and runbook from disk.
    static let minimumRebuildInterval: TimeInterval = 60

    init(sink: SpotlightSink = CoreSpotlightSink(),
         ledgerStore: SpotlightLedgerStore = SpotlightLedgerFile(),
         inMemory: @escaping () -> SpotlightIndex.Sources,
         onDisk: @escaping () -> (pages: [NotebookPage], runbooks: [DocsRunbook])) {
        self.sink = sink
        self.ledgerStore = ledgerStore
        self.inMemory = inMemory
        self.onDisk = onDisk
    }

    func observe(_ handler: @escaping () -> Void) { observers.append(handler) }

    static var enabledKinds: Set<SpotlightEntry.Kind> {
        Set(SpotlightEntry.Kind.allCases).subtracting(AppSettings.shared.spotlightDisabledKinds)
    }

    /// Arms the rebuilds. A suite or a tour never writes the real index.
    func start() {
        guard !ProcessMode.current.isIsolated, timer == nil else { return }
        isArmed = true
        // A lock change rebuilds at once: what Spotlight may show while
        // locked must not wait out the once-a-minute limit.
        AppLockGate.shared.observe { [weak self] _ in self?.rebuild() }
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil,
                                               queue: .main) { [weak self] _ in self?.appDidResignActive() }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { [weak self] _ in self?.appDidBecomeActive() }
        let tick = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in
            guard NSApp.isActive else { return }
            self?.requestRebuild()
        }
        tick.tolerance = 60
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.rebuild() }
    }

    /// The app went to the background, which is when someone reaches for
    /// Spotlight. With a password required (FR5-S-02) the previews leave the
    /// index at once, not within the minute: the strip is made from what was
    /// last written, so it reads no store, and the hashes make a second strip
    /// write nothing. The usual rebuild follows, under the once-a-minute
    /// limit, to pick up anything that changed.
    func appDidResignActive() {
        if passwordRequired() { stripPreviews() }
        requestRebuild()
    }

    /// FR5-S-02: back in front, so the previews may come back. Not urgent,
    /// so it goes through the once-a-minute limit like the background one.
    func appDidBecomeActive() {
        guard passwordRequired() else { return }
        requestRebuild()
    }

    /// FR5-S-02: rewrites the index in its locked form now, from what was
    /// last written. Nothing to do before the first write of this run: the
    /// first rebuild runs at launch, while the app is still locked.
    func stripPreviews(completion: (() -> Void)? = nil) {
        guard AppSettings.shared.spotlightEnabled, lastUpdatedAt != nil else { completion?(); return }
        write(WriteRequest(entries: nil, lockedForm: true), completion: completion)
    }

    /// FR5-S-02: at quit, with a password required, leaves the index in its
    /// locked form, so Spotlight shows no preview while the app is not
    /// running. Waits at most until `deadline`, turning the main run loop,
    /// because the index answers there. Called from the app's bounded
    /// shutdown.
    func flushForTermination(deadline: Date) {
        guard isArmed, passwordRequired() else { return }
        var finished = false
        stripPreviews { finished = true }
        while !finished, Date() < deadline {
            RunLoop.main.run(mode: .default, before: min(deadline, Date().addingTimeInterval(0.05)))
        }
        if !finished { AppLog.ui.error("spotlight: the locked form did not reach the index before quit") }
    }

    /// FR5-PF-01: a rebuild that is not urgent - the app going to the
    /// background, or the five-minute timer. Runs now if the last rebuild
    /// started a minute or more ago, and otherwise once that minute is up,
    /// with any number of requests inside the minute folded into that one.
    func requestRebuild() {
        let elapsed = lastRebuildStartedAt.map { now().timeIntervalSince($0) } ?? .infinity
        guard elapsed < Self.minimumRebuildInterval else {
            rebuild()
            return
        }
        guard deferredRebuild == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            self?.deferredRebuild = nil
            self?.rebuild()
        }
        deferredRebuild = item
        DispatchQueue.main.asyncAfter(deadline: .now() + (Self.minimumRebuildInterval - elapsed), execute: item)
    }

    /// Reads the stores and sends the index what changed since the last
    /// write. Turned off, it empties it. Runs at once; the background and
    /// timer triggers go through `requestRebuild()` instead.
    func rebuild(completion: (() -> Void)? = nil) {
        generation += 1
        let mine = generation
        lastRebuildStartedAt = now()
        deferredRebuild?.cancel()
        deferredRebuild = nil
        guard AppSettings.shared.spotlightEnabled else {
            write(WriteRequest(off: true), completion: completion)
            return
        }
        var sources = inMemory()
        let read = onDisk
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let disk = read()
            DispatchQueue.main.async {
                guard let self, mine == self.generation else { completion?(); return }
                sources.pages = disk.pages
                sources.runbooks = disk.runbooks
                let entries = SpotlightIndex.entries(from: sources, enabled: Self.enabledKinds)
                self.write(WriteRequest(entries: entries), completion: completion)
            }
        }
    }

    /// Sends the planned change and records it in the ledger. A write the
    /// index refused leaves the ledger unknown, so the next rebuild resets
    /// the index rather than trusting hashes for items that never arrived.
    /// One at a time (FR5-S-02): a write asked for while another is with the
    /// index waits for it, and a newer one replaces a waiting one.
    private func write(_ request: WriteRequest, completion: (() -> Void)?) {
        guard !writing else {
            var completions = queuedWrite?.completions ?? []
            if let completion { completions.append(completion) }
            var merged = request
            if merged.entries == nil, !merged.off { merged.entries = queuedWrite?.request.entries }
            queuedWrite = (merged, completions)
            return
        }
        writing = true
        let entries = request.off ? [] : (request.entries ?? lastEntries)
        let visible = request.off ? [] : SpotlightIndex.visible(
            entries, locked: request.lockedForm || showsLockedForm,
            lockedMode: AppSettings.shared.spotlightLockedMode)
        let current = ledger ?? ledgerStore.load()
        let (write, next) = SpotlightIndex.plan(visible: visible, ledger: current, now: now())
        let record: (Bool) -> Void = { [weak self] succeeded in
            guard let self else { completion?(); return }
            let kept = succeeded ? next : SpotlightLedger()
            if kept != current { self.ledgerStore.save(kept) }
            self.ledger = kept
            self.writing = false
            self.finish(entries: entries, written: visible.count, completion: completion)
            if let queued = self.queuedWrite {
                self.queuedWrite = nil
                self.write(queued.request) { queued.completions.forEach { $0() } }
            }
        }
        switch write {
        case .nothing: record(true)
        case .reset(let all): sink.replace(with: all, completion: record)
        case .update(let upserts, let deletions): sink.update(upserts: upserts, deletions: deletions, completion: record)
        case .removeAll: sink.removeAll { record(true) }
        }
    }

    private func finish(entries: [SpotlightEntry], written: Int, completion: (() -> Void)?) {
        lastEntries = entries
        lastWrittenCount = written
        lastUpdatedAt = Date()
        observers.forEach { $0() }
        completion?()
    }

    /// "Remove all from Spotlight": empties the index now. The setting stays
    /// as it is, so the next rebuild puts it back unless Spotlight is off.
    func removeAll(completion: (() -> Void)? = nil) {
        generation += 1
        sink.removeAll { [weak self] in
            guard let self else { completion?(); return }
            let empty = SpotlightLedger(hashes: [:], fullWriteAt: self.now())
            self.ledgerStore.save(empty)
            self.ledger = empty
            self.finish(entries: self.lastEntries, written: 0, completion: completion)
        }
    }

    /// FR5-S-02: whether the index should hold the locked form right now.
    var showsLockedForm: Bool {
        SpotlightIndex.showsLockedForm(locked: isLocked(), passwordRequired: passwordRequired(), active: isActive())
    }

    #if FM_SELFTESTS
    var debugHasDeferredRebuild: Bool { deferredRebuild != nil }
    /// Stands in for `start()`, which a suite must not call because it
    /// observes the real app and arms the real timer. Only what quit checks.
    func debugArm() { isArmed = true }
    #endif

    func count(of kind: SpotlightEntry.Kind) -> Int { lastEntries.filter { $0.kind == kind }.count }

    // MARK: Opening a result

    /// The activity Spotlight hands the app when a result is chosen. While
    /// locked it waits for the unlock (GL-09) and says on the lock screen
    /// what will open.
    @discardableResult
    func handle(identifier: String) -> Bool {
        guard let (kind, id) = SpotlightEntry.parse(identifier: identifier) else { return false }
        guard AppLockGate.shared.allows(.spotlightResult) else {
            pendingOpen = identifier
            let title = lastEntries.first { $0.identifier == identifier }?.title ?? "this \(kind.displayName.lowercased())"
            showPendingOnLock?("Unlock to open \u{201C}\(title)\u{201D}. Spotlight showed the title only.")
            return true
        }
        open?(kind, id)
        return true
    }

    /// Called on unlock: opens what Spotlight asked for while locked.
    func openPendingIfUnlocked() {
        guard let pending = pendingOpen, AppLockGate.shared.allows(.spotlightResult) else { return }
        pendingOpen = nil
        handle(identifier: pending)
    }
}
