// Grand Line - native macOS app.
//
// FA-B-01 of the 2026-12-23 full-app review: the whole-tree half of
// `ShiftGitSync`'s merge.
//
// Eight stores share one clone of the config repository, and only
// `ShiftGitSync` pulls. When both sides have new commits it merges with
// `git merge -s ours --no-commit`, which keeps this Mac's side of every path,
// and then rewrites Tasks' three list files record by record. B6 took the
// other side back for the rest of `personal-tasks/`, and stopped there. So
// for every path outside Tasks - the notebook, runbooks, whiteboards, code
// snippets, the sticky board, the reading list, the vault file, and anything
// another tool pushed to the repository - the merge commit said "this Mac's
// copy wins", and that was pushed. Reproduced: a notebook page, a runbook and
// a sticky-board file added on one Mac were deleted from the remote by the
// other Mac's merge, and then from the first Mac's own disk by its next pull.
// The commit message said "resolve 0 conflicts".
//
// This file is the per-path decision that replaces it. It is pure: it reads
// what `git diff --raw` says each side changed since the merge base, and
// `ShiftGitSync` carries the result out. Per path:
//
//  - **Changed on one side only:** that side's version, a deletion included.
//    This is also what B6's step got wrong inside Tasks: it compared this
//    Mac's tree with GitHub's rather than with the merge base, so a change
//    made only on this Mac (a setting, a completed task) was replaced by
//    GitHub's older copy.
//  - **Changed the same way on both:** nothing to do.
//  - **Changed on one side and deleted on the other:** the changed version.
//    A deletion never beats an edit, for the vault's reason: a file wrongly
//    kept is visible and deletable, and one wrongly dropped is not.
//  - **A Tasks month file changed on both** (`tasks/completed/<month>.yaml`,
//    `activity/<month>.yaml`): merged record by record, because both Macs
//    write the current month all the time and a copy of it would be data no
//    page reads.
//  - **Anything else changed on both: both versions are kept.** This Mac's
//    stays where it is and GitHub's is written to
//    `GrandLineDocs/sync-conflicts/<stamp>/<its own path>`. The merge commit
//    and the captain's log name the folder. The copies live outside every
//    store's own folder on purpose: several stores read every file in their
//    folder (`tasks/completed/` is one), and a copy there would be read back
//    as a second set of records.
//
// Tasks' three list files are not decided here. `ShiftThreeWayMerge` owns
// them, with the captain's choice for a real conflict.

import Foundation
import Yaml

/// One side's version of a path: its git mode and object id.
struct ShiftTreeEntry: Equatable {
    let mode: String
    let sha: String
}

/// What one side did to a path since the merge base. `nil` is "absent".
struct ShiftTreeChange: Equatable {
    let before: ShiftTreeEntry?
    let after: ShiftTreeEntry?
}

enum ShiftTreeMerge {

    /// What the merge does with one path GitHub's side changed.
    enum Action: Equatable {
        /// Only GitHub's side changed it, or this Mac deleted what GitHub
        /// changed: take GitHub's version.
        case takeRemote(ShiftTreeEntry)
        /// Only GitHub's side changed it, by deleting it.
        case deleteLocal
        /// A Tasks month file both sides changed, merged record by record
        /// under `listKey`. `remote` is GitHub's version, kept as a copy if
        /// the merge meets a record both sides changed differently.
        case mergeRecords(listKey: String, remote: ShiftTreeEntry)
        /// Both sides changed it differently. This Mac's stays in place and
        /// GitHub's is written as a copy.
        case keepBoth(remote: ShiftTreeEntry)
    }

    struct Step: Equatable {
        let path: String
        let action: Action

        /// Whether carrying this out rewrites the file at `path` itself. A
        /// kept-both path stays as this Mac has it and only gains a copy.
        var writesInPlace: Bool {
            if case .keepBoth = action { return false }
            return true
        }
    }

    /// Where every conflict copy lives, under one folder per merge.
    static let conflictsFolder = "GrandLineDocs/sync-conflicts"

    /// The decision for every path GitHub's side changed, in path order.
    /// Paths only this Mac changed need nothing: `-s ours` already holds
    /// them. `resolvedElsewhere` are the paths another merge owns (Tasks'
    /// three list files).
    static func plan(local: [String: ShiftTreeChange],
                     remote: [String: ShiftTreeChange],
                     resolvedElsewhere: Set<String>) -> [Step] {
        var steps: [Step] = []
        for path in remote.keys.sorted() {
            guard !resolvedElsewhere.contains(path), let theirs = remote[path] else { continue }
            guard let ours = local[path] else {
                if let after = theirs.after {
                    steps.append(Step(path: path, action: .takeRemote(after)))
                } else {
                    steps.append(Step(path: path, action: .deleteLocal))
                }
                continue
            }
            // The same change on both sides.
            if ours.after == theirs.after { continue }
            // Changed here, deleted there: this Mac's version stays.
            guard let remoteAfter = theirs.after else { continue }
            // Deleted here, changed there: the change comes back.
            guard ours.after != nil else {
                steps.append(Step(path: path, action: .takeRemote(remoteAfter)))
                continue
            }
            if let key = recordListKey(forPath: path) {
                steps.append(Step(path: path, action: .mergeRecords(listKey: key, remote: remoteAfter)))
            } else {
                steps.append(Step(path: path, action: .keepBoth(remote: remoteAfter)))
            }
        }
        return steps
    }

    /// The list key of a Tasks month file, or `nil` for any other path.
    static func recordListKey(forPath path: String) -> String? {
        let folders = [("\(ShiftGitSync.shiftSubpath)/tasks/completed/", "tasks"),
                       ("\(ShiftGitSync.shiftSubpath)/activity/", "activity")]
        for (folder, key) in folders {
            guard path.hasPrefix(folder), path.hasSuffix(".yaml") else { continue }
            let name = path.dropFirst(folder.count)
            if !name.contains("/") { return key }
        }
        return nil
    }

    // MARK: Record-level merge of a month file

    struct RecordMerge {
        let items: [Yaml]
        /// Records both sides changed differently. This Mac's version is in
        /// `items`, and the caller keeps GitHub's file as a copy.
        let conflicts: Int
    }

    /// A three-way merge of one month file's records by `id`.
    ///
    /// This Mac's records come first in their own order, then the records
    /// only GitHub's side has, in its order. A record without an id cannot
    /// be matched, so it is kept from both sides rather than guessed at.
    static func mergeRecords(base: [Yaml], local: [Yaml], remote: [Yaml]) -> RecordMerge {
        let baseByID = firstByID(base)
        let localByID = firstByID(local)
        let remoteByID = firstByID(remote)
        var out: [Yaml] = []
        var conflicts = 0
        var decided = Set<String>()

        for item in local {
            guard let id = ShiftYamlPassthrough.recordID(item) else {
                out.append(item)
                continue
            }
            // A second record with the same id on one side: kept as it is.
            guard decided.insert(id).inserted else {
                out.append(item)
                continue
            }
            let original = baseByID[id]
            guard let theirs = remoteByID[id] else {
                // Gone from GitHub's side. Dropped only if this Mac left it
                // exactly as it was; an edit here beats a deletion there.
                if original == nil || original != item { out.append(item) }
                continue
            }
            if theirs == item || original == theirs {
                out.append(item)
            } else if original == item {
                out.append(theirs)
            } else {
                conflicts += 1
                out.append(item)
            }
        }

        for item in remote {
            guard let id = ShiftYamlPassthrough.recordID(item) else {
                if !local.contains(item) && !base.contains(item) { out.append(item) }
                continue
            }
            guard localByID[id] == nil else { continue }
            guard decided.insert(id).inserted else {
                out.append(item)
                continue
            }
            // Gone from this Mac's side: dropped only if GitHub's side left
            // it exactly as it was.
            let original = baseByID[id]
            if original == nil || original != item { out.append(item) }
        }
        return RecordMerge(items: out, conflicts: conflicts)
    }

    private static func firstByID(_ items: [Yaml]) -> [String: Yaml] {
        var out: [String: Yaml] = [:]
        for item in items {
            guard let id = ShiftYamlPassthrough.recordID(item), out[id] == nil else { continue }
            out[id] = item
        }
        return out
    }

    /// The records of one revision of a month file. `[]` for an absent or
    /// empty file. `nil` for one that will not parse, or that carries any
    /// top-level key besides `key` - the rewrite writes only that list, and
    /// must not drop what it does not understand (GL-01).
    static func recordList(_ text: String?, key: String) -> [Yaml]? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
        guard let doc = try? Yaml.load(text), let dict = doc.dictionary else { return nil }
        let listKey = ShiftYamlBridge.key(key)
        guard dict.pairs.allSatisfy({ $0.key == listKey }) else { return nil }
        guard let value = dict[listKey] else { return [] }
        if case .null = value { return [] }
        return value.array
    }

    // MARK: Conflict copies

    /// The folder one merge writes its copies to: the UTC time and GitHub's
    /// commit, so two merges never share one.
    static func conflictFolder(at date: Date, remoteCommit: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let stamp = formatter.string(from: date)
        return "\(conflictsFolder)/\(stamp)-\(remoteCommit.prefix(7))"
    }

    /// Where GitHub's version of `path` is kept: its whole path, so two
    /// files with the same name in two stores cannot collide.
    static func conflictCopyPath(_ path: String, in folder: String) -> String {
        "\(folder)/\(path)"
    }

    // MARK: Parsing git's output

    /// `git diff --raw -z --no-renames --no-abbrev <from> <to>`, keyed by
    /// path. `nil` when the output is not in that shape, so a caller can
    /// refuse rather than merge on a misread.
    ///
    /// Read from the raw bytes: `SubprocessResult.stdout` is trimmed, and a
    /// path may contain anything but a NUL.
    static func parseRawDiff(_ data: Data) -> [String: ShiftTreeChange]? {
        var out: [String: ShiftTreeChange] = [:]
        let fields = data.split(separator: 0, omittingEmptySubsequences: false)
        var index = 0
        while index < fields.count {
            let header = fields[index]
            // The output ends with a NUL, which leaves one empty field.
            if header.isEmpty {
                index += 1
                continue
            }
            guard header.first == UInt8(ascii: ":"), index + 1 < fields.count else { return nil }
            let parts = String(decoding: header.dropFirst(), as: UTF8.self).split(separator: " ")
            let path = String(decoding: fields[index + 1], as: UTF8.self)
            guard parts.count == 5, !path.isEmpty else { return nil }
            let before = entry(mode: parts[0], sha: parts[2])
            let after = entry(mode: parts[1], sha: parts[3])
            out[path] = ShiftTreeChange(before: before, after: after)
            index += 2
        }
        return out
    }

    private static func entry(mode: Substring, sha: Substring) -> ShiftTreeEntry? {
        guard mode != "000000" else { return nil }
        return ShiftTreeEntry(mode: String(mode), sha: String(sha))
    }

    /// Every path `git status --porcelain=v1 -z --untracked-files=all`
    /// reports, both sides of a rename included.
    static func parseStatusPaths(_ data: Data) -> Set<String> {
        var out = Set<String>()
        let fields = data.split(separator: 0)
        var index = 0
        while index < fields.count {
            let field = fields[index]
            index += 1
            guard field.count > 3 else { continue }
            out.insert(String(decoding: field.dropFirst(3), as: UTF8.self))
            // A rename or a copy carries its source as the next field.
            let state = field[field.startIndex]
            if state == UInt8(ascii: "R") || state == UInt8(ascii: "C"), index < fields.count {
                out.insert(String(decoding: fields[index], as: UTF8.self))
                index += 1
            }
        }
        return out
    }
}
