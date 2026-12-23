// Grand Line - native macOS app.
//
// The Whiteboard's git sync, part one: the formats and the decisions. Pure
// value types and one pure planner, so every case in the table below is a
// fixture in `WhiteboardGitSyncSelfTest` rather than a hope. The git half is
// `WhiteboardGitSync.swift`.
//
// ## Where the boards go
//
// `GrandLineDocs/whiteboards/` in the same `manjesh-config` clone Tasks and
// Runbooks already use, beside `personal-tasks/` and `runbooks/`:
//
//     GrandLineDocs/whiteboards/
//         boards/<id>.excalidraw   the scene, byte for byte the local file
//         boards/<id>.json         its name, pin, dates and revision
//         deleted/<id>.json        a tombstone: this board was deleted
//
// One file per board, so two Macs editing two different boards never touch
// the same file. `thumbs/`, `trash/`, `index.json` and which board is open
// stay on each Mac: pictures are rebuilt from the scene, the trash is only
// Undo's waiting room, and the open board is a per-Mac fact.
//
// ## Why the local folder stays the source of truth
//
// The boards keep living in `whiteboards/` under the data folder, and the
// clone holds a mirror. The other git-synced stores live inside the clone
// instead, but the Whiteboard was built local-first (`index.json`, the
// trash, the per-Mac open board), and a mirror lets "sync off" be a switch
// rather than a migration.
//
// It also makes the sync safe against one hazard it cannot fix from here.
// Until FA-B-01 (2026-12-23), when `ShiftGitSync` met diverged history it
// merged with `-s ours` and took this Mac's side of every path outside
// `personal-tasks/`, and a Mac still on an older build can push such a merge
// today. A board the other Mac pushed in that window disappears from the
// merged tree, and an edit it pushed reverts. Inferring "deleted" from
// "missing in the clone" would turn that into a real deletion everywhere. So
// nothing here does:
//
//  - **A delete is an explicit tombstone**, written only when the captain
//    deleted the board on this Mac. A board merely missing from the clone is
//    exported again.
//  - **Every board carries a revision** that only grows. A remote copy with a
//    lower revision than this Mac last agreed is a revert, not an edit, and
//    this Mac's copy is exported again over it.
//
// ## The table
//
// Per board, this Mac's copy (L), the clone's (R), a tombstone (T) and the
// base (B: what this Mac and the clone last agreed). "Changed" is against B.
//
//  - Only one side changed: that side wins.
//  - Both changed the scene: **keep both**. This Mac's board keeps its id
//    and is exported over the clone's; the clone's version comes back as a
//    new board named "<name> (conflict copy)".
//  - Both changed only names or pins: field by field, this Mac's change wins
//    a field both changed.
//  - A tombstone newer than B, and L unchanged: the board is deleted here.
//    L changed since B: the edit wins and the board comes back everywhere.
//  - Deleted here, and R edited since B: the edit wins and the board comes
//    back here. Otherwise a tombstone is written.
//  - Undo after the delete was pushed: L is present again with a deleted
//    base, so it is exported over the tombstone at a higher revision.
//  - Missing here with no delete asked for (a lost file): imported again.
//
// Nothing in the table drops a board silently. The worst outcome of a race
// is a "(conflict copy)" the captain did not need, and git history keeps
// every revision either way.

import CryptoKit
import Foundation

// MARK: - The repository's files

/// `boards/<id>.json`: what the list needs, and the revision that orders
/// edits across Macs.
struct WhiteboardSyncedMeta: Codable, Equatable {
    var id: String
    var name: String
    var nameIsCustom: Bool
    var pinned: Bool
    var created: Date
    var updated: Date
    var elementCount: Int
    /// Only grows. See the file header.
    var revision: Int
    /// The scene file's SHA-256, so a Mac can compare without reading it.
    var sceneSHA256: String

    init(id: String, name: String, nameIsCustom: Bool, pinned: Bool, created: Date, updated: Date,
         elementCount: Int, revision: Int, sceneSHA256: String) {
        self.id = id
        self.name = name
        self.nameIsCustom = nameIsCustom
        self.pinned = pinned
        self.created = created
        self.updated = updated
        self.elementCount = elementCount
        self.revision = revision
        self.sceneSHA256 = sceneSHA256
    }

    // GL-01: every field but the id has a default, so a field a later build
    // adds never makes this build read a board as unreadable.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? WhiteboardBoardNaming.untitled
        nameIsCustom = try c.decodeIfPresent(Bool.self, forKey: .nameIsCustom) ?? false
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? Date(timeIntervalSince1970: 0)
        updated = try c.decodeIfPresent(Date.self, forKey: .updated) ?? created
        elementCount = try c.decodeIfPresent(Int.self, forKey: .elementCount) ?? 0
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        sceneSHA256 = try c.decodeIfPresent(String.self, forKey: .sceneSHA256) ?? ""
    }

    var board: WhiteboardBoard {
        WhiteboardBoard(id: id, name: name, nameIsCustom: nameIsCustom, created: created, updated: updated,
                        elementCount: elementCount, pinned: pinned)
    }
}

/// `deleted/<id>.json`.
struct WhiteboardTombstone: Codable, Equatable {
    var id: String
    var revision: Int
    var deleted: Date

    init(id: String, revision: Int, deleted: Date) {
        self.id = id
        self.revision = revision
        self.deleted = deleted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        deleted = try c.decodeIfPresent(Date.self, forKey: .deleted) ?? Date(timeIntervalSince1970: 0)
    }
}

// MARK: - What this Mac last agreed with the clone

/// One board's base: the copy this Mac and the clone last agreed on.
struct WhiteboardSyncBase: Codable, Equatable {
    enum State: String, Codable { case present, deleted }

    var state: State
    var revision: Int
    var sceneSHA256: String
    var name: String
    var nameIsCustom: Bool
    var pinned: Bool
    /// When a deleted base was recorded, so it can be pruned (GL-35).
    var deleted: Date?

    static func present(_ meta: WhiteboardSyncedMeta) -> WhiteboardSyncBase {
        WhiteboardSyncBase(state: .present, revision: meta.revision, sceneSHA256: meta.sceneSHA256,
                           name: meta.name, nameIsCustom: meta.nameIsCustom, pinned: meta.pinned, deleted: nil)
    }

    static func deleted(revision: Int, at date: Date) -> WhiteboardSyncBase {
        WhiteboardSyncBase(state: .deleted, revision: revision, sceneSHA256: "", name: "", nameIsCustom: false,
                           pinned: false, deleted: date)
    }

    init(state: State, revision: Int, sceneSHA256: String, name: String, nameIsCustom: Bool, pinned: Bool,
         deleted: Date?) {
        self.state = state
        self.revision = revision
        self.sceneSHA256 = sceneSHA256
        self.name = name
        self.nameIsCustom = nameIsCustom
        self.pinned = pinned
        self.deleted = deleted
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = try c.decodeIfPresent(State.self, forKey: .state) ?? .present
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 0
        sceneSHA256 = try c.decodeIfPresent(String.self, forKey: .sceneSHA256) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        nameIsCustom = try c.decodeIfPresent(Bool.self, forKey: .nameIsCustom) ?? false
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        deleted = try c.decodeIfPresent(Date.self, forKey: .deleted)
    }
}

/// `sync-state.json` in the local whiteboards folder. Per Mac, never synced
/// and never backed up: a base copied to another Mac would describe a clone
/// that Mac does not have.
struct WhiteboardSyncState: Codable, Equatable {
    var boards: [String: WhiteboardSyncBase] = [:]
    /// Boards the captain deleted here whose tombstone is not written yet.
    /// A delete is only ever this explicit record, never an absence.
    var pendingDeletes: Set<String> = []

    init(boards: [String: WhiteboardSyncBase] = [:], pendingDeletes: Set<String> = []) {
        self.boards = boards
        self.pendingDeletes = pendingDeletes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        boards = try c.decodeIfPresent([String: WhiteboardSyncBase].self, forKey: .boards) ?? [:]
        pendingDeletes = try c.decodeIfPresent(Set<String>.self, forKey: .pendingDeletes) ?? []
    }
}

// MARK: - This Mac's boards, as one pass reads them

/// What a pass saw of a local board's file, so the main thread can tell
/// whether the board changed between the read and the apply.
struct WhiteboardLocalFingerprint: Equatable {
    var size: Int
    var modified: Date?
    var name: String
    var nameIsCustom: Bool
    var pinned: Bool
}

struct WhiteboardLocalBoard: Equatable {
    var board: WhiteboardBoard
    var sceneSHA256: String
    var sceneSize: Int
    var fingerprint: WhiteboardLocalFingerprint

    func meta(revision: Int) -> WhiteboardSyncedMeta {
        WhiteboardSyncedMeta(id: board.id, name: board.name, nameIsCustom: board.nameIsCustom, pinned: board.pinned,
                             created: board.created, updated: board.updated, elementCount: board.elementCount,
                             revision: revision, sceneSHA256: sceneSHA256)
    }
}

// MARK: - The plan

/// One change a pass makes. Clone-side steps run on the git queue; local
/// steps run on the main thread, through the store.
enum WhiteboardSyncStep: Equatable {
    /// Write this Mac's board into the clone (scene and meta), and remove any
    /// tombstone for it. The base becomes `meta` once it is written.
    case export(meta: WhiteboardSyncedMeta)
    /// Remove the board's files from the clone and write a tombstone.
    case deleteRemote(id: String, tombstone: WhiteboardTombstone)
    /// A tombstone older than the board beside it: the board won.
    case removeTombstone(id: String)
    /// A board older than the tombstone beside it: the delete won.
    case removeRemoteBoard(id: String)
    /// Both sides changed the scene: copy the clone's version to a new id,
    /// in the clone, so the import below can bring it here.
    case conflictCopy(sourceID: String, copy: WhiteboardSyncedMeta)
    /// Bring the clone's board to this Mac. `expected` is the local file as
    /// the pass saw it, or `nil` for "not there"; a board that changed since
    /// is left for the next pass.
    case importBoard(meta: WhiteboardSyncedMeta, expected: WhiteboardLocalFingerprint?)
    /// Another Mac deleted the board.
    case deleteLocal(id: String, revision: Int, expected: WhiteboardLocalFingerprint)
    /// Only the base changes (two copies that already agree, a delete with
    /// nothing left to do, an old record pruned).
    case setBase(id: String, base: WhiteboardSyncBase?)
    /// A tombstone old enough to forget (GL-35).
    case pruneTombstone(id: String)
}

struct WhiteboardSyncPlan: Equatable {
    var steps: [WhiteboardSyncStep] = []
    /// Ids whose pending delete this plan settles, whatever the steps do.
    var settledDeletes: Set<String> = []

    var isEmpty: Bool { steps.isEmpty && settledDeletes.isEmpty }
}

enum WhiteboardSyncPlanner {

    /// How long a tombstone is kept. A Mac that has not synced for longer than
    /// this and still holds the board brings it back, which is the safe way
    /// for a forgotten delete to fail.
    static let tombstoneLifetime: TimeInterval = 180 * 24 * 3600

    static let conflictSuffix = " (conflict copy)"

    struct Input {
        var local: [String: WhiteboardLocalBoard]
        var remote: [String: WhiteboardSyncedMeta]
        /// Boards whose meta file would not decode. Left alone entirely: an
        /// unreadable file is not an absent one (GL-01).
        var unreadableRemote: Set<String> = []
        var tombstones: [String: WhiteboardTombstone]
        var state: WhiteboardSyncState
        var now: Date
        /// A fresh id for a conflict copy. Injectable so a fixture can name it.
        var newID: () -> String = { UUID().uuidString }
    }

    static func plan(_ input: Input) -> WhiteboardSyncPlan {
        var plan = WhiteboardSyncPlan()
        var remote = input.remote
        var tombstones = input.tombstones

        // A board and a tombstone side by side (an Undo raced a delete): the
        // higher revision wins, and the other file goes.
        for (id, tombstone) in input.tombstones {
            guard let board = remote[id] else { continue }
            if board.revision > tombstone.revision {
                plan.steps.append(.removeTombstone(id: id))
                tombstones[id] = nil
            } else {
                plan.steps.append(.removeRemoteBoard(id: id))
                remote[id] = nil
            }
        }

        let ids = Set(input.local.keys).union(remote.keys).union(tombstones.keys)
            .union(input.state.boards.keys).union(input.state.pendingDeletes)
        for id in ids.sorted() where !input.unreadableRemote.contains(id) {
            decide(id: id, local: input.local[id], remote: remote[id], tombstone: tombstones[id],
                   base: input.state.boards[id], pendingDelete: input.state.pendingDeletes.contains(id),
                   input: input, into: &plan)
        }

        // GL-35: tombstones and deleted bases do not pile up for ever.
        let horizon = input.now.addingTimeInterval(-tombstoneLifetime)
        for (id, tombstone) in tombstones where tombstone.deleted < horizon && remote[id] == nil {
            plan.steps.append(.pruneTombstone(id: id))
        }
        for (id, base) in input.state.boards where base.state == .deleted && (base.deleted ?? input.now) < horizon
            && tombstones[id] == nil && input.local[id] == nil && remote[id] == nil {
            plan.steps.append(.setBase(id: id, base: nil))
        }
        return plan
    }

    // MARK: One board

    private static func decide(id: String, local: WhiteboardLocalBoard?, remote: WhiteboardSyncedMeta?,
                               tombstone: WhiteboardTombstone?, base: WhiteboardSyncBase?, pendingDelete: Bool,
                               input: Input, into plan: inout WhiteboardSyncPlan) {
        let baseRevision = base?.revision ?? 0

        if pendingDelete {
            // A pending delete for a board that is still here: the pass read
            // the folder just before the delete moved the file, or Undo put
            // it back and its own note (which clears the delete) is on the
            // way. Either way this pass has nothing reliable to act on.
            guard local == nil else { return }
            plan.settledDeletes.insert(id)
            do {
                if let remote, let base, base.state == .present, remote.revision > base.revision {
                    // Edited on another Mac after this Mac last saw it: the
                    // edit wins over the delete, and the board comes back.
                    plan.steps.append(.importBoard(meta: remote, expected: nil))
                } else if remote != nil || (tombstone == nil && base?.state == .present) {
                    let revision = max(baseRevision, remote?.revision ?? 0, tombstone?.revision ?? 0) + 1
                    plan.steps.append(.deleteRemote(id: id, tombstone: WhiteboardTombstone(
                        id: id, revision: revision, deleted: input.now)))
                } else if let tombstone {
                    plan.steps.append(.setBase(id: id, base: .deleted(revision: tombstone.revision, at: input.now)))
                } else if base != nil {
                    plan.steps.append(.setBase(id: id, base: nil))
                }
                return
            }
        }

        switch (local, remote) {
        case let (l?, r?):
            bothPresent(l, r, base: base, input: input, into: &plan)

        case let (l?, nil):
            if let tombstone {
                switch base?.state {
                case .present?:
                    if tombstone.revision > baseRevision {
                        if changed(l, since: base) {
                            // Edited here after the other Mac deleted it.
                            plan.steps.append(.export(meta: l.meta(revision: tombstone.revision + 1)))
                        } else {
                            plan.steps.append(.deleteLocal(id: id, revision: tombstone.revision,
                                                           expected: l.fingerprint))
                        }
                    } else {
                        // A tombstone older than what this Mac exported.
                        plan.steps.append(.export(meta: l.meta(revision: baseRevision + 1)))
                    }
                case .deleted?:
                    // Undo, after the delete was already pushed.
                    plan.steps.append(.export(meta: l.meta(revision: max(baseRevision, tombstone.revision) + 1)))
                case nil:
                    // Never synced here. Keep it rather than guess.
                    plan.steps.append(.export(meta: l.meta(revision: tombstone.revision + 1)))
                }
            } else {
                // New here, or gone from the clone without a delete (a revert
                // by a `-s ours` merge, a file removed by hand): exported.
                plan.steps.append(.export(meta: l.meta(revision: baseRevision + 1)))
            }

        case let (nil, r?):
            switch base?.state {
            case .present?, nil:
                // New from another Mac, or missing here with no delete asked
                // for: either way the clone's copy is the one to keep.
                plan.steps.append(.importBoard(meta: r, expected: nil))
            case .deleted?:
                if r.revision > baseRevision {
                    plan.steps.append(.importBoard(meta: r, expected: nil))
                } else {
                    // The delete this Mac pushed was reverted: write it again.
                    plan.steps.append(.deleteRemote(id: id, tombstone: WhiteboardTombstone(
                        id: id, revision: max(baseRevision, r.revision + 1), deleted: input.now)))
                }
            }

        case (nil, nil):
            guard let base, base.state == .present else { return }
            if let tombstone, tombstone.revision > baseRevision {
                plan.steps.append(.setBase(id: id, base: .deleted(revision: tombstone.revision, at: input.now)))
            } else {
                // Gone from both sides with no delete anywhere. Nothing is
                // left to bring back; forget it rather than keep a base that
                // describes nothing.
                plan.steps.append(.setBase(id: id, base: nil))
            }
        }
    }

    private static func bothPresent(_ l: WhiteboardLocalBoard, _ r: WhiteboardSyncedMeta, base: WhiteboardSyncBase?,
                                    input: Input, into plan: inout WhiteboardSyncPlan) {
        guard let base else {
            // First sync of a board both sides hold.
            if l.sceneSHA256 == r.sceneSHA256 {
                mergeMeta(l, r, base: nil, into: &plan)
            } else {
                conflict(l, r, input: input, into: &plan)
            }
            return
        }
        if base.state == .deleted {
            // Here again after a delete (Undo, or the board saved again).
            if r.revision > base.revision {
                if l.sceneSHA256 == r.sceneSHA256 { mergeMeta(l, r, base: nil, into: &plan) }
                else { conflict(l, r, input: input, into: &plan) }
            } else {
                plan.steps.append(.export(meta: l.meta(revision: max(base.revision, r.revision) + 1)))
            }
            return
        }
        let localChanged = changed(l, since: base)
        if r.revision > base.revision {
            if !localChanged {
                plan.steps.append(.importBoard(meta: r, expected: l.fingerprint))
            } else if l.sceneSHA256 == r.sceneSHA256 || r.sceneSHA256 == base.sceneSHA256
                        || l.sceneSHA256 == base.sceneSHA256 {
                // At most one side changed the scene: no conflict to keep,
                // only names and pins to merge.
                mergeMeta(l, r, base: base, into: &plan)
            } else {
                conflict(l, r, input: input, into: &plan)
            }
        } else if r.revision < base.revision {
            // A revert (see the file header): this Mac's copy goes back.
            plan.steps.append(.export(meta: l.meta(revision: base.revision + 1)))
        } else if r.sceneSHA256 != base.sceneSHA256 {
            // The same revision with another scene: two Macs exported one
            // revision each from the same base. Keep both.
            if l.sceneSHA256 == r.sceneSHA256 {
                mergeMeta(l, r, base: nil, into: &plan)
            } else {
                conflict(l, r, input: input, into: &plan)
            }
        } else if localChanged {
            plan.steps.append(.export(meta: l.meta(revision: base.revision + 1)))
        } else if !sameMeta(r, base) {
            // The clone's names or pins moved without a new revision (a hand
            // edit). Its file is what the other Macs read, so it is adopted.
            plan.steps.append(.importBoard(meta: r, expected: l.fingerprint))
        }
    }

    /// Scenes that differ, changed on both sides.
    private static func conflict(_ l: WhiteboardLocalBoard, _ r: WhiteboardSyncedMeta, input: Input,
                                 into plan: inout WhiteboardSyncPlan) {
        var copy = r
        copy.id = input.newID()
        copy.name = copyName(r.name)
        copy.nameIsCustom = true
        copy.pinned = false
        copy.revision = 1
        // The copy is taken first, before the export below overwrites the
        // clone's file it is copied from.
        plan.steps.append(.conflictCopy(sourceID: r.id, copy: copy))
        plan.steps.append(.importBoard(meta: copy, expected: nil))
        // The clone's version is kept now, so it is this board's base even
        // if the export below is held back (a board over the size limit):
        // the next pass must not copy the same version again.
        plan.steps.append(.setBase(id: r.id, base: .present(r)))
        plan.steps.append(.export(meta: l.meta(revision: max(r.revision, input.state.boards[l.board.id]?.revision ?? 0) + 1)))
    }

    /// The scene is agreed (or only one side changed it): merge the name and
    /// the pin field by field, this Mac winning a field both changed.
    private static func mergeMeta(_ l: WhiteboardLocalBoard, _ r: WhiteboardSyncedMeta, base: WhiteboardSyncBase?,
                                  into plan: inout WhiteboardSyncPlan) {
        let localNameChanged = base.map { l.board.name != $0.name || l.board.nameIsCustom != $0.nameIsCustom } ?? true
        let localPinChanged = base.map { l.board.pinned != $0.pinned } ?? true
        // The scene side: whichever changed it, or this Mac's when neither did.
        let sceneFromRemote = base.map { l.sceneSHA256 == $0.sceneSHA256 && r.sceneSHA256 != $0.sceneSHA256 } ?? false
        var merged = sceneFromRemote ? r : l.meta(revision: r.revision)
        merged.name = localNameChanged ? l.board.name : r.name
        merged.nameIsCustom = localNameChanged ? l.board.nameIsCustom : r.nameIsCustom
        merged.pinned = localPinChanged ? l.board.pinned : r.pinned
        merged.created = min(l.board.created, r.created)

        if merged == r {
            // The clone already holds the merged board.
            if l.meta(revision: r.revision) == r {
                plan.steps.append(.setBase(id: r.id, base: .present(r)))
            } else {
                plan.steps.append(.importBoard(meta: r, expected: l.fingerprint))
            }
            return
        }
        merged.revision = r.revision + 1
        plan.steps.append(.export(meta: merged))
        if sceneFromRemote || merged.name != l.board.name || merged.nameIsCustom != l.board.nameIsCustom
            || merged.pinned != l.board.pinned {
            // This Mac's copy needs the merge too. The export lands first, so
            // the import reads the merged board from the clone.
            plan.steps.append(.importBoard(meta: merged, expected: l.fingerprint))
        }
    }

    static func copyName(_ name: String) -> String {
        let room = WhiteboardBoardNaming.maxLength * 2 - conflictSuffix.count
        return (name.count > room ? String(name.prefix(room)) : name) + conflictSuffix
    }

    static func changed(_ l: WhiteboardLocalBoard, since base: WhiteboardSyncBase?) -> Bool {
        guard let base, base.state == .present else { return true }
        return l.sceneSHA256 != base.sceneSHA256 || l.board.name != base.name
            || l.board.nameIsCustom != base.nameIsCustom || l.board.pinned != base.pinned
    }

    private static func sameMeta(_ r: WhiteboardSyncedMeta, _ base: WhiteboardSyncBase) -> Bool {
        r.name == base.name && r.nameIsCustom == base.nameIsCustom && r.pinned == base.pinned
    }
}

// MARK: - Hashing

enum WhiteboardSyncHash {
    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
