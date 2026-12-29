// Grand Line - native macOS app.
//
// Shift <-> Yaml conversions, and the one place that reads/writes a Shift
// YAML file end to end. Uses the vendored `Yaml` library (Vendor/YamlSwift)
// for parsing and `YamlBeautify.dump` for serialization - deliberately not a
// second hand-rolled YAML writer, so this file automatically inherits
// YamlBeautify's order-preservation and quote-preservation patches (see
// YamlBeautify.swift's header) for free: a value round-tripped through
// `Yaml.load` -> mutate -> `YamlBeautify.dump` keeps whatever key order and
// scalar quoting the file already had, and every string field this file
// writes fresh is written double-quoted (`.string(_, quoted: .double)`) so a
// later beautify pass doesn't have to guess whether it needs quoting.

import Foundation
import Yaml

enum ShiftYaml {

    // MARK: Scalar helpers

    private static func str(_ s: String) -> Yaml { .string(s, quoted: .double) }

    private static func strOpt(_ s: String?) -> Yaml { s.map(str) ?? .null }

    private static func optString(_ y: Yaml) -> String? {
        switch y {
        case .null: return nil
        case .string(let s, _): return s.isEmpty ? nil : s
        default: return nil
        }
    }

    private static func reqString(_ y: Yaml) -> String {
        optString(y) ?? ""
    }

    // MARK: Subtask

    static func toYaml(_ s: ShiftSubtask) -> Yaml {
        var m = YamlOrderedMap()
        m[str("id")] = str(s.id)
        m[str("title")] = str(s.title)
        m[str("done")] = .bool(s.done)
        return .dictionary(m)
    }

    static func subtask(from y: Yaml) -> ShiftSubtask? {
        guard let dict = y.dictionary else { return nil }
        return ShiftSubtask(
            id: reqString(dict[str("id")] ?? .null),
            title: reqString(dict[str("title")] ?? .null),
            done: dict[str("done")]?.bool ?? false
        )
    }

    // MARK: Known keys (B23 / GL-01's second half)

    /// Every key this build writes for a task, follow-up and project.
    ///
    /// `ShiftYamlPassthrough` keeps anything *not* in these sets and writes it
    /// straight back, so a field a newer build added survives this build
    /// rewriting the whole file. Adding a field to one of those models means
    /// adding its key here in the same change - otherwise this build treats
    /// its own output as foreign and writes the key twice.
    /// `ShiftStoreSelfTest.checkUnknownKeyPassthrough` asserts a round trip
    /// leaves no duplicated keys, which is what catches that mistake.
    static let taskKnownKeys: Set<String> = [
        "id", "title", "description", "status", "priority", "due_date", "due_time",
        "project_id", "tags", "created_at", "updated_at", "completed_at", "notes",
        "subtasks", "has_attachment", "recurrence", "reminder_minutes_before",
        "series_id", "occurrence", "occurrence_time", "estimate_minutes",
    ]

    static let followUpKnownKeys: Set<String> = [
        "id", "title", "status", "priority", "follow_up_at", "follow_up_time",
        "related_task_id", "project_id", "notes", "reminder_minutes_before",
    ]

    static let projectKnownKeys: Set<String> = [
        "id", "name", "description", "status", "start_date", "due_date", "created_at",
    ]

    // MARK: Task

    static func toYaml(_ t: ShiftTask) -> Yaml {
        var m = YamlOrderedMap()
        m[str("id")] = str(t.id)
        m[str("title")] = str(t.title)
        m[str("description")] = str(t.description)
        m[str("status")] = str(t.status.rawValue)
        m[str("priority")] = str(t.priority.rawValue)
        m[str("due_date")] = strOpt(t.dueDate)
        m[str("due_time")] = strOpt(t.dueTime)
        m[str("project_id")] = strOpt(t.projectID)
        m[str("tags")] = .array(t.tags.map(str))
        m[str("created_at")] = str(t.createdAt)
        m[str("updated_at")] = str(t.updatedAt)
        m[str("completed_at")] = strOpt(t.completedAt)
        m[str("notes")] = strOpt(t.notes)
        m[str("subtasks")] = .array(t.subtasks.map(toYaml))
        m[str("has_attachment")] = .bool(t.hasAttachment)
        // F5. Both keys are written unconditionally (as `null` when unset),
        // matching how every other optional field on this type is written -
        // a key that appears only sometimes reads, in a hand-edited file, as
        // a key the format does not have.
        m[str("recurrence")] = strOpt(t.recurrence?.ruleText)
        m[str("reminder_minutes_before")] = t.reminderMinutesBefore.map { Yaml.int($0) } ?? .null
        // The repeating-series identity. Written the same unconditional way,
        // and listed in `taskKnownKeys`, because a key this build reads must
        // also be one it writes - otherwise the passthrough would put a stale
        // copy back beside the struct's own value.
        m[str("series_id")] = strOpt(t.seriesID)
        m[str("occurrence")] = strOpt(t.occurrence)
        m[str("occurrence_time")] = strOpt(t.occurrenceTime)
        // FA-UX-07. Written the same unconditional way. A build that
        // predates it keeps the key through its passthrough.
        m[str("estimate_minutes")] = t.estimateMinutes.map { Yaml.int($0) } ?? .null
        return .dictionary(m)
    }

    static func task(from y: Yaml) -> ShiftTask? {
        guard let dict = y.dictionary else { return nil }
        let id = reqString(dict[str("id")] ?? .null)
        guard !id.isEmpty else { return nil }
        let subtasksYaml = dict[str("subtasks")]?.array ?? []
        return ShiftTask(
            id: id,
            title: reqString(dict[str("title")] ?? .null),
            description: reqString(dict[str("description")] ?? .null),
            status: ShiftTaskStatus(rawValue: reqString(dict[str("status")] ?? .null)) ?? .todo,
            priority: ShiftPriority(rawValue: reqString(dict[str("priority")] ?? .null)) ?? .normal,
            dueDate: optString(dict[str("due_date")] ?? .null),
            dueTime: optString(dict[str("due_time")] ?? .null),
            projectID: optString(dict[str("project_id")] ?? .null),
            tags: (dict[str("tags")]?.array ?? []).compactMap { optString($0) },
            createdAt: reqString(dict[str("created_at")] ?? .null),
            updatedAt: reqString(dict[str("updated_at")] ?? .null),
            completedAt: optString(dict[str("completed_at")] ?? .null),
            notes: optString(dict[str("notes")] ?? .null),
            subtasks: subtasksYaml.compactMap(subtask(from:)),
            hasAttachment: dict[str("has_attachment")]?.bool ?? false,
            // F5. Absent on every task file written before this field
            // existed, and `ShiftRecurrence.parse` returns `nil` for a rule
            // it cannot read rather than guessing at a frequency - so an
            // unreadable rule costs the repeat, never the task (GL-01's own
            // "a new field needs a default on read" lesson, which this type
            // takes by hand because it is not `Codable`).
            recurrence: optString(dict[str("recurrence")] ?? .null).flatMap(ShiftRecurrence.parse),
            reminderMinutesBefore: dict[str("reminder_minutes_before")]?.int,
            seriesID: optString(dict[str("series_id")] ?? .null),
            occurrence: optString(dict[str("occurrence")] ?? .null),
            occurrenceTime: optString(dict[str("occurrence_time")] ?? .null),
            // FA-UX-07. Absent on every file written before it, and a value
            // that is not a sensible length reads as no estimate.
            estimateMinutes: dict[str("estimate_minutes")]?.int.flatMap(ShiftEstimate.sanitized)
        )
    }

    // MARK: Follow-up

    static func toYaml(_ f: ShiftFollowUp) -> Yaml {
        var m = YamlOrderedMap()
        m[str("id")] = str(f.id)
        m[str("title")] = str(f.title)
        m[str("status")] = str(f.status.rawValue)
        m[str("priority")] = str(f.priority.rawValue)
        m[str("follow_up_at")] = strOpt(f.followUpAt)
        m[str("follow_up_time")] = strOpt(f.followUpTime)
        m[str("related_task_id")] = strOpt(f.relatedTaskID)
        m[str("project_id")] = strOpt(f.projectID)
        m[str("notes")] = strOpt(f.notes)
        // Written unconditionally, as on a task (see `toYaml(_: ShiftTask)`).
        m[str("reminder_minutes_before")] = f.reminderMinutesBefore.map { Yaml.int($0) } ?? .null
        return .dictionary(m)
    }

    static func followUp(from y: Yaml) -> ShiftFollowUp? {
        guard let dict = y.dictionary else { return nil }
        let id = reqString(dict[str("id")] ?? .null)
        guard !id.isEmpty else { return nil }
        return ShiftFollowUp(
            id: id,
            title: reqString(dict[str("title")] ?? .null),
            status: ShiftFollowUpStatus(rawValue: reqString(dict[str("status")] ?? .null)) ?? .pending,
            priority: ShiftPriority(rawValue: reqString(dict[str("priority")] ?? .null)) ?? .normal,
            followUpAt: optString(dict[str("follow_up_at")] ?? .null),
            followUpTime: optString(dict[str("follow_up_time")] ?? .null),
            relatedTaskID: optString(dict[str("related_task_id")] ?? .null),
            projectID: optString(dict[str("project_id")] ?? .null),
            notes: optString(dict[str("notes")] ?? .null),
            // Absent on every follow-up written before this field existed,
            // which reads as "the default lookahead" - exactly what those
            // follow-ups had.
            reminderMinutesBefore: dict[str("reminder_minutes_before")]?.int
        )
    }

    // MARK: Project

    static func toYaml(_ p: ShiftProject) -> Yaml {
        var m = YamlOrderedMap()
        m[str("id")] = str(p.id)
        m[str("name")] = str(p.name)
        m[str("description")] = str(p.description)
        m[str("status")] = str(p.status.rawValue)
        m[str("start_date")] = strOpt(p.startDate)
        m[str("due_date")] = strOpt(p.dueDate)
        m[str("created_at")] = str(p.createdAt)
        // S13. Written as `.null` when unset, like every optional key here.
        m[str("hue")] = strOpt(p.hue?.rawValue)
        return .dictionary(m)
    }

    static func project(from y: Yaml) -> ShiftProject? {
        guard let dict = y.dictionary else { return nil }
        let id = reqString(dict[str("id")] ?? .null)
        guard !id.isEmpty else { return nil }
        return ShiftProject(
            id: id,
            name: reqString(dict[str("name")] ?? .null),
            description: reqString(dict[str("description")] ?? .null),
            status: ShiftProjectStatus(rawValue: reqString(dict[str("status")] ?? .null)) ?? .notStarted,
            startDate: optString(dict[str("start_date")] ?? .null),
            dueDate: optString(dict[str("due_date")] ?? .null),
            createdAt: reqString(dict[str("created_at")] ?? .null),
            // S13. A missing or unknown key is "no stored hue", never a
            // decode failure (GL-01).
            hue: optString(dict[str("hue")] ?? .null).flatMap(HelmDomainHue.init(rawValue:))
        )
    }

    // MARK: Note

    static func toYaml(_ n: ShiftNote) -> Yaml {
        var m = YamlOrderedMap()
        m[str("id")] = str(n.id)
        m[str("title")] = str(n.title)
        m[str("body")] = str(n.body)
        m[str("created_at")] = str(n.createdAt)
        return .dictionary(m)
    }

    static func note(from y: Yaml) -> ShiftNote? {
        guard let dict = y.dictionary else { return nil }
        let id = reqString(dict[str("id")] ?? .null)
        guard !id.isEmpty else { return nil }
        return ShiftNote(
            id: id,
            title: reqString(dict[str("title")] ?? .null),
            body: reqString(dict[str("body")] ?? .null),
            createdAt: reqString(dict[str("created_at")] ?? .null)
        )
    }

    // MARK: Activity

    static func toYaml(_ a: ShiftActivityEntry) -> Yaml {
        var m = YamlOrderedMap()
        m[str("id")] = str(a.id)
        m[str("timestamp")] = str(a.timestamp)
        m[str("kind")] = str(a.kind)
        m[str("summary")] = str(a.summary)
        m[str("target_id")] = strOpt(a.targetID)
        // F7. Written as `.null` rather than omitted when absent, matching
        // every other optional key this file emits - the beautifier drops a
        // null on dump either way, and a reader defaults the missing key.
        m[str("duration_seconds")] = a.durationSeconds.map { Yaml.int($0) } ?? .null
        return .dictionary(m)
    }

    static func activity(from y: Yaml) -> ShiftActivityEntry? {
        guard let dict = y.dictionary else { return nil }
        let id = reqString(dict[str("id")] ?? .null)
        guard !id.isEmpty else { return nil }
        return ShiftActivityEntry(
            id: id,
            timestamp: reqString(dict[str("timestamp")] ?? .null),
            kind: reqString(dict[str("kind")] ?? .null),
            summary: reqString(dict[str("summary")] ?? .null),
            targetID: optString(dict[str("target_id")] ?? .null),
            // Missing on every entry written before F7 - `.int` on a `.null`
            // is `nil`, which is exactly the default this field wants.
            durationSeconds: dict[str("duration_seconds")]?.int
        )
    }

    // MARK: Settings

    static func toYaml(_ s: ShiftSettings) -> Yaml {
        var m = YamlOrderedMap()
        m[str("sync_status")] = str(s.syncStatus)
        m[str("all_day_reminder_at")] = str(s.allDayReminderAt)
        return .dictionary(m)
    }

    static func settings(from y: Yaml) -> ShiftSettings {
        guard let dict = y.dictionary else { return ShiftSettings() }
        return ShiftSettings(
            syncStatus: optString(dict[str("sync_status")] ?? .null) ?? "Synced",
            // Kept as written, even when it is not a time this build can
            // read: the fallback happens where the value is used, so a
            // hand-edited typo is still in the file for the captain to fix.
            allDayReminderAt: clockText(dict[str("all_day_reminder_at")] ?? .null)
                ?? ShiftDue.defaultAllDayReminderAt
        )
    }

    /// A time-of-day scalar as `"HH:MM"`, however the YAML parser typed it.
    ///
    /// A person writes `all_day_reminder_at: 07:30` without quotes, and YAML
    /// 1.1 (which `YamlSwift` follows) reads an unquoted `07:30` as a
    /// **base-60 integer**, 450. Without this the captain's own edit would
    /// read as "not set" and quietly fall back to 09:00.
    private static func clockText(_ y: Yaml) -> String? {
        if case .int(let minutes) = y, (0..<(24 * 60)).contains(minutes) {
            return String(format: "%02d:%02d", minutes / 60, minutes % 60)
        }
        return optString(y)
    }

    // MARK: Whole-document (top-level `<key>: [ ... ]` mapping)

    /// Reads `path`, parses it as a single YAML document, and returns the
    /// array under `key` (empty if the file doesn't exist yet or the key is
    /// missing) - the shared shape every list file
    /// (active/completed/follow-ups/projects/notes/activity) uses.
    static func readList(path: String, key: String) -> [Yaml] {
        switch readListChecked(path: path, key: key) {
        case .ok(let items): return items
        case .missing, .parseFailed: return []
        }
    }

    /// GL-01: the same read, but able to tell the caller *why* it came back
    /// empty. `readList` collapses "this file does not exist yet" and "this
    /// file has a YAML syntax error in it" into the same empty array, and
    /// `ShiftStore` then wrote that empty array straight back over the real
    /// data on the next mutation (and `ShiftGitSync` pushed the wipe). Any
    /// caller that can go on to *write* the same file must use this variant
    /// and refuse the write on `.parseFailed`.
    ///
    /// `.missing` covers both "no file" and "empty file" - genuinely nothing
    /// to lose. A file that parses but has no `key` in it is `.ok([])`: the
    /// document is intact and legitimately holds no items (that is exactly
    /// what `writeList` produces for an empty list).
    ///
    /// `.parseFailed` also covers a file that exists but cannot be read at
    /// all, or whose bytes are not UTF-8 (REL-21): there is real data there
    /// that this process cannot understand, which is the state that case
    /// already means to every caller.
    enum ListRead {
        case ok([Yaml])
        case missing
        case parseFailed
    }

    /// The 1-based line a YAML document fails to parse at, or `nil` when the
    /// document parses or the line cannot be placed (UI-31: the Tasks page's
    /// failed-read card names the file *and* the line).
    ///
    /// The vendored parser's error carries no line number - it carries the
    /// text from the failure point onward ("expected colon, near \"...\"",
    /// up to 50 characters, with newlines escaped). So the line is where that
    /// text starts in the document. Ambiguity (the same 50 characters twice)
    /// resolves to the first occurrence; a snippet that cannot be found
    /// returns `nil` rather than a guess.
    static func parseFailureLine(text: String) -> Int? {
        do {
            _ = try Yaml.load(text)
            return nil
        } catch Yaml.ResultError.message(let message?) {
            guard let near = message.range(of: "near \"", options: .backwards) else { return nil }
            var snippet = String(message[near.upperBound...])
            if snippet.hasSuffix("\"") { snippet.removeLast() }
            snippet = snippet
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\\r", with: "\r")
                .replacingOccurrences(of: "\\\"", with: "\"")
            guard !snippet.isEmpty else {
                // The failure is at the end of the document.
                return text.components(separatedBy: "\n").count
            }
            guard let found = text.range(of: snippet) else { return nil }
            return text[..<found.lowerBound].filter { $0 == "\n" }.count + 1
        } catch {
            return nil
        }
    }

    static func readListChecked(path: String, key: String) -> ListRead {
        guard let text = readTextChecked(path: path) else { return .parseFailed }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .missing }
        guard let doc = try? Yaml.load(text) else { return .parseFailed }
        // A non-null document that is not a mapping at all (a bare scalar, a
        // top-level sequence) is not something `writeList` can ever produce,
        // so treat it as damage rather than as an empty list.
        guard let dict = doc.dictionary else { return .parseFailed }
        return .ok(dict[str(key)]?.array ?? [])
    }

    /// The text of `path` for the two checked readers above: `""` for a file
    /// that does not exist (which they read as `.missing`), and `nil` for one
    /// that exists but cannot be read or is not UTF-8.
    ///
    /// REL-21: both readers used `try? String(contentsOfFile:encoding:)`,
    /// which returns `nil` for a missing file, a permission error, an I/O
    /// error and a single Latin-1 byte alike, and they read all four as
    /// `.missing`. `ShiftStore` then wrote a fresh `settings.yaml` over a real
    /// one at load, and the Reading List and the Sticky Board started empty
    /// and overwrote their file on the next edit. An unreadable file now
    /// reads as `.parseFailed` - "present, and this process cannot understand
    /// it" - which every caller already backs up and refuses to write over.
    private static func readTextChecked(path: String) -> String? {
        switch StoreLoadFailure.readText(URL(fileURLWithPath: path)) {
        case .absent: return ""
        case .text(let text): return text
        case .unreadable(let reason):
            AppLog.store.error("\(path, privacy: .public) could not be read: \(reason, privacy: .public)")
            return nil
        }
    }

    /// Serializes `items` under `key` as one YAML document and writes it to
    /// `path` atomically, creating parent directories as needed.
    static func writeList(path: String, key: String, items: [Yaml]) throws {
        var m = YamlOrderedMap()
        m[str(key)] = .array(items)
        let text = YamlBeautify.dump([.dictionary(m)])
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (text + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// Reads a flat mapping document (`settings.yaml`'s shape) rather than a
    /// `key: [ ... ]` list.
    static func readMapping(path: String) -> Yaml? {
        switch readMappingChecked(path: path) {
        case .ok(let doc): return doc
        case .missing, .parseFailed: return nil
        }
    }

    /// `readMapping`'s GL-01 counterpart - see `readListChecked`.
    enum MappingRead {
        case ok(Yaml)
        case missing
        case parseFailed
    }

    static func readMappingChecked(path: String) -> MappingRead {
        guard let text = readTextChecked(path: path) else { return .parseFailed }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .missing }
        guard let doc = try? Yaml.load(text), doc.dictionary != nil else { return .parseFailed }
        return .ok(doc)
    }

    static func writeMapping(path: String, doc: Yaml) throws {
        let text = YamlBeautify.dump([doc])
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (text + "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}
