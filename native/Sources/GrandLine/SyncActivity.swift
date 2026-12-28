// Grand Line - native macOS app.
//
// FA-UX-02 of the 2026-12-23 full-app review: sync a person can see.
//
// Eight stores share one clone of the sync repository, and each page used to
// say something different about it: "saved on this machine", "synced",
// "Local only", "Stored locally". None of them said when the last sync
// happened, what it brought in from the other Mac, or that a merge had kept
// two versions of a file (FA-B-01's conflict copies, which went into a folder
// nobody was told about).
//
// This is the one place that knows. `ShiftGitSync.shared` reports every pull,
// push and merge here, the shared pass (`GitSyncCoordinator`) reports a
// store whose files were held back, and the toolbar's sync item and its panel
// (`SyncPanelController`) read it. Nothing here runs git: it records what the
// sync already did.
//
// Three states, and only three, are what a page shows (FA-UX-03): "On this
// Mac" when nothing is set up to leave this Mac, "Synced" and "Sync problem".
// "Syncing…" is the passing form of "Synced", and a Tasks merge that waits on
// the captain's choice is a sync problem that names what to do.

import Foundation
import Yaml

// MARK: - What arrived

/// What one pull brought in from the other Mac, counted per kind of thing.
struct SyncArrival: Equatable, Codable, Sendable {

    enum Kind: String, Codable, CaseIterable, Sendable {
        case note, task, followUp, project, runbook, board, snippet, link, stickyNote, secrets, other

        /// The noun for `count` of this kind, in the panel's sentence.
        func phrase(_ count: Int) -> String {
            switch self {
            case .note: return CountWords.counted(count, "note")
            case .task: return CountWords.counted(count, "task")
            case .followUp: return CountWords.counted(count, "follow-up")
            case .project: return CountWords.counted(count, "project")
            case .runbook: return CountWords.counted(count, "runbook")
            case .board: return CountWords.counted(count, "whiteboard")
            case .snippet: return CountWords.counted(count, "code snippet")
            case .link: return CountWords.counted(count, "saved link")
            case .stickyNote: return CountWords.counted(count, "sticky note")
            case .secrets: return "your secrets"
            case .other: return CountWords.counted(count, "other file")
            }
        }
    }

    /// How many of each kind changed. Kinds with nothing are left out.
    var counts: [Kind: Int]
    /// Files a merge kept both versions of (FA-B-01). This Mac's version
    /// stayed in place, the other's went under `ShiftTreeMerge.conflictsFolder`.
    var conflictCopies: Int
    var at: Date

    var isEmpty: Bool { counts.values.allSatisfy { $0 == 0 } && conflictCopies == 0 }

    /// "3 notes and 1 task from your other Mac". In `Kind`'s order, so the
    /// same pull always reads the same way.
    var summary: String {
        let parts = Kind.allCases.compactMap { kind -> String? in
            guard let count = counts[kind], count > 0 else { return nil }
            return kind.phrase(count)
        }
        guard !parts.isEmpty else {
            return conflictCopies > 0 ? "Changes from your other Mac" : "Nothing new from your other Mac"
        }
        return Self.joined(parts) + " from your other Mac"
    }

    /// "a", "a and b", "a, b and c".
    static func joined(_ parts: [String]) -> String {
        guard parts.count > 1 else { return parts.first ?? "" }
        return parts.dropLast().joined(separator: ", ") + " and " + (parts.last ?? "")
    }

    // MARK: Building one

    /// The record files whose changes are counted per record rather than per
    /// file, relative to the clone, with the YAML key that holds the list.
    static let recordFiles: [String: (key: String, kind: Kind)] = [
        "\(ShiftGitSync.shiftSubpath)/tasks/active.yaml": ("tasks", .task),
        "\(ShiftGitSync.shiftSubpath)/follow-ups/follow-ups.yaml": ("follow_ups", .followUp),
        "\(ShiftGitSync.shiftSubpath)/projects/projects.yaml": ("projects", .project),
        "\(ReadingListGitSync.subpath)/links.yaml": ("links", .link),
        "\(StickyBoardGitSync.stickyBoardSubpath)/notes.yaml": ("notes", .stickyNote),
    ]

    /// The kind a changed path counts as, or nil for a path that is not
    /// worth naming (a board's index, a link's cached icon, git's own files).
    static func kind(of path: String) -> Kind? {
        if let record = recordFiles[path] { return record.kind }
        func under(_ folder: String) -> Bool { path.hasPrefix(folder + "/") }
        let ext = (path as NSString).pathExtension.lowercased()
        if under(ShiftTreeMerge.conflictsFolder) { return nil }
        if under(NotebookGitSync.notebookSubpath) { return ext == "md" ? .note : nil }
        if under(DocsRunbookGitSync.runbooksSubpath) { return ext == "md" ? .runbook : nil }
        if under(WhiteboardGitSync.whiteboardsSubpath) { return ext == "excalidraw" ? .board : nil }
        if under(CodePreviewGitSync.snippetsSubpath) {
            return (path as NSString).lastPathComponent.hasPrefix(".") ? nil : .snippet
        }
        if under(ReadingListGitSync.subpath) || under(StickyBoardGitSync.stickyBoardSubpath) { return nil }
        if under(CredentialVaultGitSync.vaultSubpath) { return .secrets }
        if under(ShiftGitSync.shiftSubpath) { return nil }
        if path.hasPrefix(".git") { return nil }
        return .other
    }

    /// One arrival from the paths a pull changed. `changedRecords` gives,
    /// per record file, how many records differ (`changedRecordCount`); a
    /// record file missing from it counts as one change.
    static func make(changedPaths: [String], changedRecords: [String: Int], at: Date) -> SyncArrival {
        var counts: [Kind: Int] = [:]
        var copies = 0
        var sawSecrets = false
        for path in changedPaths {
            if path.hasPrefix(ShiftTreeMerge.conflictsFolder + "/") {
                copies += 1
                continue
            }
            guard let kind = kind(of: path) else { continue }
            if kind == .secrets {
                // The vault is one sealed file set: "your secrets", once.
                if !sawSecrets { counts[.secrets, default: 0] += 1 }
                sawSecrets = true
                continue
            }
            let amount = recordFiles[path] != nil ? (changedRecords[path] ?? 1) : 1
            counts[kind, default: 0] += amount
        }
        return SyncArrival(counts: counts.filter { $0.value > 0 }, conflictCopies: copies, at: at)
    }

    /// How many records in a YAML list differ between two versions of one
    /// file, matched by their `id`: added, removed or changed. `nil` when
    /// either side is present and will not parse, which the caller counts
    /// as one change rather than guessing (GL-14).
    static func changedRecordCount(old: String?, new: String?, key: String) -> Int? {
        guard let before = records(old, key: key), let after = records(new, key: key) else { return nil }
        var changed = 0
        for (id, record) in after where before[id] != record { changed += 1 }
        for id in before.keys where after[id] == nil { changed += 1 }
        return changed
    }

    private static func records(_ text: String?, key: String) -> [String: Yaml]? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [:] }
        guard let doc = try? Yaml.load(text), let dictionary = doc.dictionary else { return nil }
        let items = dictionary[.string(key, quoted: .double)]?.array ?? []
        var out: [String: Yaml] = [:]
        for (index, item) in items.enumerated() {
            // A record with no id is still a record: keyed by its place.
            let id = item.dictionary?[.string("id", quoted: .double)]?.string ?? "#\(index)"
            out[id] = item
        }
        return out
    }
}

// MARK: - The activity

/// What the app's sync did, read by the toolbar's sync item and its panel.
///
/// `@unchecked Sendable`: every stored value lives behind `lock`. It is
/// written from the shared git queue and read on main, so a torn read of a
/// `Phase` with a `String` payload is the same race GL-28 names.
final class SyncActivity: @unchecked Sendable {

    enum Phase: Equatable, Sendable {
        /// Nothing is set up to leave this Mac: there is no clone to sync.
        case onThisMac
        /// Set up, and nothing heard from the sync yet this launch.
        case checking
        /// Local changes waiting for the pass, or a pass on its way.
        case syncing
        case synced
        /// A Tasks merge waits on the captain's choice of version.
        case needsChoice(String)
        case problem(String)
    }

    /// The three words a page shows (FA-UX-03).
    enum Word: Equatable, Sendable {
        case onThisMac, synced, problem

        var text: String {
            switch self {
            case .onThisMac: return "On this Mac"
            case .synced: return "Synced"
            case .problem: return "Sync problem"
            }
        }
    }

    struct Snapshot: Equatable, Sendable {
        var phase: Phase
        /// When a pull or a push last reached the other side.
        var lastSynced: Date?
        var lastArrival: SyncArrival?
        /// Stores whose own files were held back, by name, with the reason.
        var held: [String: String]
        /// What the last failure said, kept after it clears so the panel can
        /// say why "On this Mac" when a clone could not be made.
        var lastFailure: String?

        var word: Word {
            switch phase {
            case .onThisMac: return .onThisMac
            case .checking, .syncing, .synced: return held.isEmpty ? .synced : .problem
            case .needsChoice, .problem: return .problem
            }
        }

        /// The chip's own text: the word, or "Syncing…" while a pass runs.
        var chipText: String {
            if phase == .syncing, held.isEmpty { return "Syncing\u{2026}" }
            return word.text
        }
    }

    static let shared = SyncActivity(defaults: AppDefaults.store,
                                     initiallySetUp: SyncActivity.cloneExists(at: ShiftGitSync.resolveDefaultWorkingTree()))

    enum Keys {
        static let lastSynced = "fm.sync.lastSynced"
        static let lastArrival = "fm.sync.lastArrival"
    }

    private let lock = NSLock()
    private var snapshot: Snapshot
    private var handlers: [UUID: Handler] = [:]

    /// A handler runs on the main thread, so it may touch views.
    typealias Handler = @MainActor @Sendable (Snapshot) -> Void
    private let defaults: UserDefaults?

    /// `defaults` nil keeps nothing between launches (a suite's instance).
    init(defaults: UserDefaults?, initiallySetUp: Bool) {
        self.defaults = defaults
        let lastSynced = defaults?.object(forKey: Keys.lastSynced) as? Date
        let arrival = (defaults?.data(forKey: Keys.lastArrival)).flatMap { try? JSONDecoder().decode(SyncArrival.self, from: $0) }
        snapshot = Snapshot(phase: initiallySetUp ? .checking : .onThisMac, lastSynced: lastSynced,
                            lastArrival: arrival, held: [:], lastFailure: nil)
    }

    static func cloneExists(at workingTree: URL) -> Bool {
        FileManager.default.fileExists(atPath: workingTree.appendingPathComponent(".git").path)
    }

    var current: Snapshot {
        lock.lock(); defer { lock.unlock() }
        return snapshot
    }

    // MARK: Observing

    /// Fires on the main queue with the current snapshot, then on every
    /// change. Keep the token; `stopObserving` drops the handler.
    @discardableResult
    func observe(_ handler: @escaping Handler) -> UUID {
        let token = UUID()
        lock.lock()
        handlers[token] = handler
        let now = snapshot
        lock.unlock()
        DispatchQueue.main.async { MainActor.assumeIsolated { handler(now) } }
        return token
    }

    func stopObserving(_ token: UUID) {
        lock.lock()
        handlers[token] = nil
        lock.unlock()
    }

    private func update(_ change: (inout Snapshot) -> Void) {
        lock.lock()
        var next = snapshot
        change(&next)
        guard next != snapshot else { lock.unlock(); return }
        let persistSynced = next.lastSynced != snapshot.lastSynced ? next.lastSynced : nil
        let persistArrival = next.lastArrival != snapshot.lastArrival ? next.lastArrival : nil
        snapshot = next
        let delivered = Array(handlers.values)
        let sent = next
        lock.unlock()
        if let persistSynced { defaults?.set(persistSynced, forKey: Keys.lastSynced) }
        if let persistArrival, let data = try? JSONEncoder().encode(persistArrival) {
            defaults?.set(data, forKey: Keys.lastArrival)
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { delivered.forEach { $0(sent) } } }
    }

    // MARK: Recording (the shared git queue)

    /// Whether a clone exists to sync. Without one the phase is "On this
    /// Mac" whatever the stores report, because nothing leaves this Mac.
    func recordSetUp(_ setUp: Bool, failure: String? = nil) {
        update { snapshot in
            if let failure { snapshot.lastFailure = failure }
            if !setUp {
                snapshot.phase = .onThisMac
            } else if snapshot.phase == .onThisMac {
                snapshot.phase = .checking
            }
        }
    }

    /// The shared sync's status (`ShiftGitSync.Status`), which every pass
    /// and every pull sets.
    func record(_ status: ShiftGitSync.Status) {
        update { snapshot in
            guard snapshot.phase != .onThisMac else { return }
            switch status {
            case .synced: snapshot.phase = .synced
            case .localChanges, .syncing: snapshot.phase = .syncing
            case .failed(let reason):
                snapshot.phase = .problem(reason)
                snapshot.lastFailure = reason
            case .conflict(let fileCount):
                snapshot.phase = .needsChoice(Self.choiceReason(fileCount: fileCount))
            }
        }
    }

    static func choiceReason(fileCount: Int) -> String {
        "Tasks changed on both Macs in \(CountWords.counted(fileCount, "file")). Open Tasks and choose which version to keep."
    }

    /// A pull or a push reached the other side.
    func recordReachedRemote(at date: Date = Date()) {
        update { $0.lastSynced = date }
    }

    /// A pull brought something in. An empty arrival is not recorded, so
    /// the panel keeps saying what the last real one was.
    func recordArrival(_ arrival: SyncArrival) {
        guard !arrival.isEmpty else { return }
        update { $0.lastArrival = arrival }
    }

    /// One store's files were held back by the shared pass, or not.
    func recordHeld(store: String, reason: String?) {
        update { $0.held[store] = reason }
    }
}

// MARK: - Words for the panel

enum SyncWords {

    /// "just now", "2 minutes ago", "yesterday", from a fixed clock.
    static func ago(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "just now" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return CountWords.counted(minutes, "minute") + " ago" }
        let hours = minutes / 60
        if hours < 24 { return CountWords.counted(hours, "hour") + " ago" }
        let days = hours / 24
        return days == 1 ? "yesterday" : CountWords.counted(days, "day") + " ago"
    }

    /// The panel's headline: "Synced 2 minutes ago", "On this Mac".
    static func headline(_ snapshot: SyncActivity.Snapshot, now: Date) -> String {
        switch snapshot.phase {
        case .onThisMac: return "On this Mac"
        case .syncing: return "Syncing\u{2026}"
        case .needsChoice, .problem: return "Sync problem"
        case .checking, .synced:
            guard snapshot.held.isEmpty else { return "Sync problem" }
            guard let last = snapshot.lastSynced else { return snapshot.phase == .checking ? "Checking\u{2026}" : "Synced" }
            return "Synced " + ago(last, now: now)
        }
    }

    /// One sentence under the headline: what is wrong, or where things go.
    static func detail(_ snapshot: SyncActivity.Snapshot) -> String {
        switch snapshot.phase {
        case .onThisMac:
            return "Everything you save stays on this Mac. Nothing is copied anywhere else."
        case .needsChoice(let reason), .problem(let reason):
            return reason
        case .checking, .syncing, .synced:
            if let (store, reason) = snapshot.held.sorted(by: { $0.key < $1.key }).first {
                return "\(store) is not syncing: \(reason)"
            }
            return "Your tasks, notes, boards and links are copied to \(ConfigRepoWording.destination()) "
                + "and kept in step with your other Mac."
        }
    }
}

// MARK: - Conflict copies on disk

/// FA-B-01's conflict copies, as they stand on disk: what the panel offers
/// to show. Counted when the panel opens, not on a timer (GL-13).
enum SyncConflictCopies {

    /// GL-35: a folder somebody filled by hand is counted no further.
    static let countCap = 999

    /// Regular files under `folder`, hidden ones left out. Zero for a folder
    /// that is not there, which is the usual case.
    static func count(in folder: URL) -> Int {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                                                          options: [.skipsHiddenFiles]) else { return 0 }
        var count = 0
        for case let url as URL in walker {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            count += 1
            if count >= countCap { break }
        }
        return count
    }
}
