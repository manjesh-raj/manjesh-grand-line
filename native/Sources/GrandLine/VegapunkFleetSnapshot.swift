// Grand Line - native macOS app.
//
// Vegapunk, Phase 0 ("the desk"): the decoded shape of firstmate's fleet
// snapshot, which `bin/fm-fleet-snapshot.sh --json` prints with the schema id
// `fm-fleet-snapshot.v1`.
//
// firstmate stays the only engine. This page does not read firstmate's state
// files itself: the snapshot script reads them, and this file decodes what the
// script prints. The script's own header (lines 4-140) is the contract, and
// `docs/history/51-vegapunk.md` records which of its fields the page reads.
//
// Three rules shape every type below.
//
//   - Every field is optional on the wire. Each one is read with
//     `decodeIfPresent` through `lenient`, so a missing key, a null and a
//     value of a type this build did not expect all read as nil (GL-01). One
//     surprising field never blanks the page, and a nil is drawn as unknown,
//     never as a zero (GL-14).
//   - Unknown keys are ignored. firstmate adds fields freely, and the snapshot
//     already carries several this page does not read (`secondmate_current`,
//     `contributions` and others).
//   - A different schema id is a plain error (`VegapunkSnapshotError`), never
//     a best-effort decode. A later schema may mean something else by the same
//     key, so the page says the fleet could not be read rather than guess.
//
// The enum-like strings (a backlog row's state, a hold's bucket, a crew state)
// stay strings here. Their typed views keep any value this build does not know
// as `.other(raw)`, so nothing is mapped onto a known case by guess.
//
// Pure Foundation, no view: `VegapunkSnapshotSelfTest` drives it headless.

import Foundation

// MARK: - The snapshot

/// One `fm-fleet-snapshot.v1` object.
struct VegapunkFleetSnapshot: Equatable, Sendable {
    /// The one schema id this build reads.
    static let schemaID = "fm-fleet-snapshot.v1"

    var schema: String
    /// When firstmate took the snapshot, as it wrote it and as a date.
    var generatedRaw: String?
    var generated: Date?
    /// The home the script resolved.
    var fmHome: String?
    var backlog: Backlog
    /// One per task metadata record, sorted by id.
    var tasks: [CrewTask]
    /// The `data/<id>/report.md` pointers that exist.
    var scoutReports: [ScoutReport]
    var mainInventory: MainInventory?
    /// Phase 1: the captain's own words that started each task, by task id,
    /// from the task's brief beside the snapshot (`VegapunkBrief`). Not part
    /// of the script's JSON: the source fills it in after decoding, off the
    /// main thread, for the tasks a card is drawn for.
    var youAsked: [String: String] = [:]
    /// Phase 5: each decision card's preview, by task id, read by the source
    /// with the briefs (`VegapunkPreview.states`). Not part of the script's
    /// JSON either.
    var previews: [String: VegapunkPreviewState] = [:]

    /// The preview a decision card for `taskID` shows. A reading that did not
    /// come through the source has read no file, and says so.
    func preview(for taskID: String) -> VegapunkPreviewState {
        if let read = previews[taskID] { return read }
        return VegapunkPreview.unread(task(id: taskID)?.preview)
    }

    /// The task whose id is `id`, if the snapshot has one.
    func task(id: String?) -> CrewTask? {
        guard let id else { return nil }
        return tasks.first { $0.id == id }
    }

    /// `data/backlog.md`, in the order firstmate wrote it.
    struct Backlog: Equatable, Sendable {
        var path: String?
        /// `false` when the home has no backlog file. Unknown when nil.
        var present: Bool?
        var records: [BacklogRecord]
    }

    /// One row of the backlog: In flight, Queued or Done.
    ///
    /// A canonical row is structured. A free-form line in those sections is
    /// kept as an unstructured record with only its text (`raw`, `body_lines`).
    struct BacklogRecord: Equatable, Sendable {
        var order: Int?
        var id: String?
        var stateRaw: String?
        var structured: Bool?
        var kind: String?
        var title: String?
        var repo: String?
        var since: String?
        var priority: String?
        var links: [String]
        var prURL: String?
        var reportPath: String?
        var blockedBy: String?
        var blockedByIDs: [String]
        var unresolvedBlockerIDs: [String]
        var blockedReason: String?
        var holdReason: String?
        var holdKind: String?
        var holdUntil: String?
        var holdSet: String?
        var holdAgeDays: Int?
        var holdBucketRaw: String?
        var captainActionable: Bool?
        var currentRole: String?
        var bodyLines: [String]
        var bodyExcerpt: String?
        var localNote: String?
        var raw: String?
        var merged: String?
        var completion: Completion?

        struct Completion: Equatable, Sendable {
            var verb: String?
            var date: String?
        }

        var state: VegapunkRecordState { VegapunkRecordState(raw: stateRaw) }
        var holdBucket: VegapunkHoldBucket? { holdBucketRaw.map(VegapunkHoldBucket.init(raw:)) }

        /// A captain hold of any bucket. firstmate's own rule: every captain
        /// hold carries exactly one bucket, and a row with none is not a hold.
        var isCaptainHold: Bool { holdBucketRaw != nil }

        /// Waiting on the captain now. The contract defines
        /// `captain_actionable` as exactly `hold_bucket == "live"`. The bucket
        /// stands in only when an older snapshot left the flag out.
        var isWaitingOnCaptain: Bool {
            if let captainActionable { return captainActionable }
            return holdBucket == .live
        }

        /// A free-form line rather than a canonical row.
        var isUnstructured: Bool { structured == false || (structured == nil && id == nil) }

        /// The row's words as firstmate wrote them: the title, else the id,
        /// else the raw line.
        var words: String {
            if let title = title?.trimmedNonEmpty { return title }
            if let id = id?.trimmedNonEmpty { return id }
            return Self.plainLine(raw) ?? ""
        }

        /// The day the row was completed: `completion.date`, else `merged`.
        var completedOn: String? { completion?.date?.trimmedNonEmpty ?? merged?.trimmedNonEmpty }

        /// A backlog line without its list marker ("- [ ] "), as text.
        static func plainLine(_ raw: String?) -> String? {
            guard var line = raw?.trimmingCharacters(in: .whitespaces), !line.isEmpty else { return nil }
            for marker in ["- [ ] ", "- [x] ", "- [X] ", "- ", "* "] where line.hasPrefix(marker) {
                line = String(line.dropFirst(marker.count))
                break
            }
            return line.trimmedNonEmpty
        }
    }

    /// One crewmate's task: its metadata, its crew state and its hints.
    struct CrewTask: Equatable, Sendable {
        var id: String?
        var kind: String?
        var harness: String?
        var mode: String?
        var branch: String?
        var project: String?
        var backend: String?
        /// The remote host for a task that runs on another Mac. firstmate
        /// does not collect a remote endpoint's liveness here, so its crew
        /// state is "unknown" by design.
        var remote: String?
        /// The model and the effort the task was spawned with, as its meta
        /// file names them. `fm-fleet-snapshot.sh` does not write either key
        /// yet, so the snapshot source fills both from the meta file itself
        /// where the snapshot has none (`VegapunkTaskMeta`). A key the
        /// snapshot does carry is taken as it is.
        var model: String?
        var effort: String?
        var lastEvent: StatusEvent?
        var reportPresent: Bool?
        var reportPath: String?
        var worktreePresent: Bool?
        var currentState: CurrentState?
        var endpointExists: Bool?
        var endpointStatus: String?
        var prURL: String?
        /// Phase 4: the crewmate's own statement of its change's risk, in
        /// Infinitary's shape (`VegapunkRisk`). `fm-fleet-snapshot.sh` writes
        /// no `risk` key today, so this is nil and the merge card reads "Not
        /// declared". It is read when present, as `model` and `effort` are,
        /// so a later snapshot can add it with no change here.
        var risk: VegapunkRisk?
        /// Phase 5: the page the crewmate wrote for the captain to try, as
        /// `paths.preview` names it (`VegapunkPreview`). The snapshot writes
        /// no such key today, so this is nil and a decision card shows no
        /// Preview section (C8 of the card enhancements). Read when present,
        /// as `risk` is.
        var preview: VegapunkPreviewPointer?
        var openDecisions: [OpenDecision]
        var pendingDecision: Bool?
        var blockedEvent: Bool?
        var lastEventText: String?
        /// The task's own backlog row, as the snapshot copied it.
        var backlog: BacklogRecord?

        var isRemote: Bool { remote?.trimmedNonEmpty != nil }
        var crewState: VegapunkCrewState { VegapunkCrewState(raw: currentState?.state) }
    }

    /// `fm-crew-state.sh <id>`'s line, kept in its parts.
    struct CurrentState: Equatable, Sendable {
        var state: String?
        var source: String?
        var detail: String?
        var raw: String?
        var observedAt: String?
        var freshness: String?
    }

    /// The last line of a task's status log. Historical, never the current
    /// state.
    struct StatusEvent: Equatable, Sendable {
        var state: String?
        var note: String?
        var raw: String?
        var ageSeconds: Int?
    }

    /// A keyed question a crewmate left open (`needs-decision [key=...]`).
    struct OpenDecision: Equatable, Sendable {
        var key: String?
        var verb: String?
        var summary: String?
    }

    struct ScoutReport: Equatable, Sendable {
        var id: String?
        var path: String?
        var kind: String?
    }

    /// firstmate's own check of the backlog against the task records.
    struct MainInventory: Equatable, Sendable {
        var valid: Bool?
        var reason: String?
        var orphanInFlight: [String]
        var unstructuredCurrentCount: Int?
    }
}

// MARK: - Typed views of firstmate's words

/// A backlog row's section.
enum VegapunkRecordState: Equatable, Sendable {
    case inFlight, queued, done
    case other(String)

    init(raw: String?) {
        switch raw {
        case "in_flight": self = .inFlight
        case "queued": self = .queued
        case "done": self = .done
        default: self = .other(raw ?? "")
        }
    }
}

/// `hold_bucket`, the snapshot's one classification of a captain hold.
enum VegapunkHoldBucket: Equatable, Sendable {
    /// Waiting on the captain now.
    case live
    /// Put aside until `hold_until`.
    case dated
    /// An undated hold old enough that firstmate stops calling it live.
    case aged
    /// Waiting on another task first.
    case blocked
    case other(String)

    init(raw: String) {
        switch raw {
        case "live": self = .live
        case "dated": self = .dated
        case "aged": self = .aged
        case "blocked": self = .blocked
        default: self = .other(raw)
        }
    }
}

/// The state word of `fm-crew-state.sh`'s line.
enum VegapunkCrewState: Equatable, Sendable {
    case working, parked, done, blocked, paused, failed, unknown
    case other(String)

    /// A missing state is unknown: the snapshot did not say, and nothing here
    /// guesses (GL-14).
    init(raw: String?) {
        switch raw?.trimmedNonEmpty {
        case "working"?: self = .working
        case "parked"?: self = .parked
        case "done"?: self = .done
        case "blocked"?: self = .blocked
        case "paused"?: self = .paused
        case "failed"?: self = .failed
        case "unknown"?, nil: self = .unknown
        case let other?: self = .other(other)
        }
    }

    /// The word as the page shows it.
    var title: String {
        switch self {
        case .working: return "Working"
        case .parked: return "Parked"
        case .done: return "Done"
        case .blocked: return "Blocked"
        case .paused: return "Paused"
        case .failed: return "Failed"
        case .unknown: return "Unknown"
        case .other(let raw): return raw.prefix(1).uppercased() + raw.dropFirst()
        }
    }

    /// A state that asks the captain to look: the study's attention cards.
    var needsAttention: Bool {
        switch self {
        case .blocked, .failed, .unknown: return true
        case .working, .parked, .done, .paused, .other: return false
        }
    }
}

// MARK: - Decoding

/// Why a snapshot's bytes could not become a `VegapunkFleetSnapshot`.
enum VegapunkSnapshotError: Error, Equatable, Sendable {
    /// Not a JSON object at all.
    case notJSON
    /// A JSON object whose `schema` is not `fm-fleet-snapshot.v1`.
    case wrongSchema(found: String?)
}

extension VegapunkFleetSnapshot {
    /// Decodes `data`, or throws `VegapunkSnapshotError`. The schema id is
    /// checked before anything else is read.
    static func decode(_ data: Data) throws -> VegapunkFleetSnapshot {
        let decoder = JSONDecoder()
        let probe: SchemaProbe
        do {
            probe = try decoder.decode(SchemaProbe.self, from: data)
        } catch {
            throw VegapunkSnapshotError.notJSON
        }
        guard probe.schema == schemaID else { throw VegapunkSnapshotError.wrongSchema(found: probe.schema) }
        do {
            return try decoder.decode(VegapunkFleetSnapshot.self, from: data)
        } catch {
            throw VegapunkSnapshotError.notJSON
        }
    }

    /// The top level's `schema`, read before the rest.
    private struct SchemaProbe: Decodable {
        let schema: String?
        enum CodingKeys: String, CodingKey { case schema }
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            schema = container.lenient(.schema)
        }
    }
}

extension VegapunkFleetSnapshot: Decodable {
    private enum CodingKeys: String, CodingKey {
        case schema, generated, backlog, tasks
        case fmHome = "fm_home"
        case scoutReports = "scout_reports"
        case mainInventory = "main_inventory"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = c.lenient(.schema) ?? ""
        generatedRaw = c.lenient(.generated)
        generated = VegapunkTime.instant(generatedRaw)
        fmHome = c.lenient(.fmHome)
        backlog = c.lenient(.backlog) ?? Backlog(path: nil, present: nil, records: [])
        tasks = c.lenientList(.tasks)
        scoutReports = c.lenientList(.scoutReports)
        mainInventory = c.lenient(.mainInventory)
    }
}

extension VegapunkFleetSnapshot.Backlog: Decodable {
    private enum CodingKeys: String, CodingKey { case path, present, records }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = c.lenient(.path)
        present = c.lenient(.present)
        records = c.lenientList(.records)
    }
}

extension VegapunkFleetSnapshot.BacklogRecord: Decodable {
    private enum CodingKeys: String, CodingKey {
        case order, id, state, structured, kind, title, repo, since, priority, links, raw, merged, completion
        case prURL = "pr_url"
        case reportPath = "report_path"
        case blockedBy = "blocked_by"
        case blockedByIDs = "blocked_by_ids"
        case unresolvedBlockerIDs = "unresolved_blocker_ids"
        case blockedReason = "blocked_reason"
        case holdReason = "hold_reason"
        case holdKind = "hold_kind"
        case holdUntil = "hold_until"
        case holdSet = "hold_set"
        case holdAgeDays = "hold_age_days"
        case holdBucket = "hold_bucket"
        case captainActionable = "captain_actionable"
        case currentRole = "current_role"
        case bodyLines = "body_lines"
        case bodyExcerpt = "body_excerpt"
        case localNote = "local_note"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        order = c.lenient(.order)
        id = c.lenient(.id)
        stateRaw = c.lenient(.state)
        structured = c.lenient(.structured)
        kind = c.lenient(.kind)
        title = c.lenient(.title)
        repo = c.lenient(.repo)
        since = c.lenient(.since)
        priority = c.lenient(.priority)
        links = c.lenientList(.links)
        prURL = c.lenient(.prURL)
        reportPath = c.lenient(.reportPath)
        blockedBy = c.lenient(.blockedBy)
        blockedByIDs = c.lenientList(.blockedByIDs)
        unresolvedBlockerIDs = c.lenientList(.unresolvedBlockerIDs)
        blockedReason = c.lenient(.blockedReason)
        holdReason = c.lenient(.holdReason)
        holdKind = c.lenient(.holdKind)
        holdUntil = c.lenient(.holdUntil)
        holdSet = c.lenient(.holdSet)
        holdAgeDays = c.lenient(.holdAgeDays)
        holdBucketRaw = c.lenient(.holdBucket)
        captainActionable = c.lenient(.captainActionable)
        currentRole = c.lenient(.currentRole)
        bodyLines = c.lenientList(.bodyLines)
        bodyExcerpt = c.lenient(.bodyExcerpt)
        localNote = c.lenient(.localNote)
        raw = c.lenient(.raw)
        merged = c.lenient(.merged)
        completion = c.lenient(.completion)
    }
}

extension VegapunkFleetSnapshot.BacklogRecord.Completion: Decodable {
    private enum CodingKeys: String, CodingKey { case verb, date }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        verb = c.lenient(.verb)
        date = c.lenient(.date)
    }
}

extension VegapunkFleetSnapshot.CrewTask: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, kind, harness, mode, branch, project, backend, remote, paths, endpoint, pr, hints, backlog
        case model, effort, risk
        case currentState = "current_state"
    }
    /// `remote` as the script writes it: `{"host": ..., "root": ...}`.
    private enum RemoteKeys: String, CodingKey { case host }
    private enum PathsKeys: String, CodingKey {
        case report, worktree, preview
        case statusLog = "status_log"
    }
    private enum PresenceKeys: String, CodingKey { case path, present }
    private enum StatusLogKeys: String, CodingKey {
        case lastEvent = "last_event"
    }
    private enum EndpointKeys: String, CodingKey { case exists, status }
    private enum PRKeys: String, CodingKey { case url }
    private enum HintsKeys: String, CodingKey {
        case openDecisions = "open_decisions"
        case pendingDecision = "pending_decision"
        case blockedEvent = "blocked_event"
        case lastEventText = "last_event_text"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(.id)
        kind = c.lenient(.kind)
        harness = c.lenient(.harness)
        mode = c.lenient(.mode)
        branch = c.lenient(.branch)
        project = c.lenient(.project)
        backend = c.lenient(.backend)
        // The script writes an object with the host in it. A bare string is
        // read too, as the host, so an older fixture still reads as remote.
        remote = c.lenient(.remote) ?? c.lenientNested(keyedBy: RemoteKeys.self, .remote)?.lenient(.host)
        model = c.lenient(.model)
        effort = c.lenient(.effort)
        currentState = c.lenient(.currentState)
        backlog = c.lenient(.backlog)

        let paths = c.lenientNested(keyedBy: PathsKeys.self, .paths)
        let statusLog = paths?.lenientNested(keyedBy: StatusLogKeys.self, .statusLog)
        lastEvent = statusLog?.lenient(.lastEvent)
        let report = paths?.lenientNested(keyedBy: PresenceKeys.self, .report)
        reportPresent = report?.lenient(.present)
        reportPath = report?.lenient(.path)
        let worktree = paths?.lenientNested(keyedBy: PresenceKeys.self, .worktree)
        worktreePresent = worktree?.lenient(.present)
        preview = Self.previewPointer(in: paths)

        let endpoint = c.lenientNested(keyedBy: EndpointKeys.self, .endpoint)
        endpointExists = endpoint?.lenient(.exists)
        endpointStatus = endpoint?.lenient(.status)

        let pr = c.lenientNested(keyedBy: PRKeys.self, .pr)
        prURL = pr?.lenient(.url)
        risk = c.lenient(.risk)

        let hints = c.lenientNested(keyedBy: HintsKeys.self, .hints)
        openDecisions = hints?.lenientList(.openDecisions) ?? []
        pendingDecision = hints?.lenient(.pendingDecision)
        blockedEvent = hints?.lenient(.blockedEvent)
        lastEventText = hints?.lenient(.lastEventText)
    }

    /// Phase 5: `paths.preview`. Missing or null is no pointer, and an object
    /// is read as `{path, present}`. A value of any other shape is a pointer
    /// that cannot say, so it reads as unknown, never as there.
    private static func previewPointer(in paths: KeyedDecodingContainer<PathsKeys>?) -> VegapunkPreviewPointer? {
        guard let paths, paths.contains(.preview), (try? paths.decodeNil(forKey: .preview)) == false else {
            return nil
        }
        guard let object = paths.lenientNested(keyedBy: PresenceKeys.self, .preview) else {
            return VegapunkPreviewPointer(path: nil, present: nil)
        }
        return VegapunkPreviewPointer(path: object.lenient(.path), present: object.lenient(.present))
    }
}

extension VegapunkFleetSnapshot.CurrentState: Decodable {
    private enum CodingKeys: String, CodingKey {
        case state, source, detail, raw, freshness
        case observedAt = "observed_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = c.lenient(.state)
        source = c.lenient(.source)
        detail = c.lenient(.detail)
        raw = c.lenient(.raw)
        observedAt = c.lenient(.observedAt)
        freshness = c.lenient(.freshness)
    }
}

extension VegapunkFleetSnapshot.StatusEvent: Decodable {
    private enum CodingKeys: String, CodingKey {
        case state, note, raw
        case ageSeconds = "age_seconds"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        state = c.lenient(.state)
        note = c.lenient(.note)
        raw = c.lenient(.raw)
        ageSeconds = c.lenient(.ageSeconds)
    }
}

extension VegapunkFleetSnapshot.OpenDecision: Decodable {
    private enum CodingKeys: String, CodingKey { case key, verb, summary }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = c.lenient(.key)
        verb = c.lenient(.verb)
        summary = c.lenient(.summary)
    }
}

extension VegapunkFleetSnapshot.ScoutReport: Decodable {
    private enum CodingKeys: String, CodingKey { case id, path, kind }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(.id)
        path = c.lenient(.path)
        kind = c.lenient(.kind)
    }
}

extension VegapunkFleetSnapshot.MainInventory: Decodable {
    private enum CodingKeys: String, CodingKey {
        case valid, reason
        case orphanInFlight = "orphan_in_flight"
        case unstructuredCurrentCount = "unstructured_current_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        valid = c.lenient(.valid)
        reason = c.lenient(.reason)
        orphanInFlight = c.lenientList(.orphanInFlight)
        unstructuredCurrentCount = c.lenient(.unstructuredCurrentCount)
    }
}

// MARK: - Lenient reads

// Internal rather than private: Phase 3's inbox receipts
// (`VegapunkInboxLine.swift`) read firstmate's JSON the same way.
extension KeyedDecodingContainer {
    /// `decodeIfPresent`, with a value of an unexpected type read as nil
    /// rather than failing the whole snapshot.
    func lenient<T: Decodable>(_ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }

    /// An array whose elements that cannot be read are skipped, one at a time.
    func lenientList<T: Decodable>(_ key: Key) -> [T] {
        let list: VegapunkLossyList<T>? = lenient(key)
        return list?.elements ?? []
    }

    /// A nested object, or nil when the key is missing or is not an object.
    func lenientNested<NestedKey: CodingKey>(keyedBy type: NestedKey.Type,
                                             _ key: Key) -> KeyedDecodingContainer<NestedKey>? {
        guard (try? decodeNil(forKey: key)) == false else { return nil }
        return try? nestedContainer(keyedBy: type, forKey: key)
    }
}

/// An array read element by element, so one malformed element costs that
/// element and not the list.
struct VegapunkLossyList<Element: Decodable>: Decodable {
    let elements: [Element]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements: [Element] = []
        while !container.isAtEnd {
            if let element = try? container.decode(Element.self) {
                elements.append(element)
            } else if (try? container.decode(VegapunkSkippedValue.self)) == nil {
                // Nothing could move the cursor on. Stop rather than spin.
                break
            }
        }
        self.elements = elements
    }
}

/// Reads any JSON value and keeps nothing: how a malformed element is passed.
struct VegapunkSkippedValue: Decodable {
    init(from decoder: Decoder) throws {}
}

// MARK: - Dates

/// firstmate's two time shapes: an instant ("2026-12-17T10:00:00Z") and a
/// bare day ("2026-12-16").
/// A crewmate's model and effort, read from firstmate's own record of its
/// task, `state/<task id>.meta`, where firstmate writes `model=` and
/// `effort=` when it starts the task. `fm-fleet-snapshot.sh` copies neither
/// key into the snapshot,
/// so without this every ship flew the sloop's sail whatever its effort (the
/// captain's report: two max-effort crewmates drawn as one-sail sloops).
///
/// Read only, off the main thread (the snapshot source's decode queue), for
/// a task whose snapshot row lacks a key: a key the snapshot carries wins.
/// The same rules as the brief reader's (`VegapunkBrief.youAsked`): a task
/// id that is not a plain slug is skipped, a file is read to a limit, and
/// only so many are opened in one reading (GL-35). Only a regular file is
/// read, so a link or a pipe in `state/` is passed over rather than followed
/// or waited on. firstmate's own reader, `fm_meta_get`, takes the last
/// `key=` line, and so does this.
enum VegapunkTaskMeta {
    static let readLimit = 16 * 1024
    static let maximumTasks = 80

    /// Where firstmate keeps a task's meta file.
    static func path(home: URL, taskID: String) -> URL {
        home.appendingPathComponent("state", isDirectory: true).appendingPathComponent(taskID + ".meta")
    }

    /// The last `model=` and `effort=` in a meta file's text, trimmed. An
    /// empty value is no value.
    static func values(in text: String) -> (model: String?, effort: String?) {
        var model: String?, effort: String?
        for line in text.split(omittingEmptySubsequences: true, whereSeparator: \.isNewline) {
            if line.hasPrefix("model=") { model = String(line.dropFirst("model=".count)) }
            if line.hasPrefix("effort=") { effort = String(line.dropFirst("effort=".count)) }
        }
        return (model?.trimmedNonEmpty, effort?.trimmedNonEmpty)
    }

    /// `tasks` with each missing model and effort filled from its meta file.
    static func filling(_ tasks: [VegapunkFleetSnapshot.CrewTask], home: URL) -> [VegapunkFleetSnapshot.CrewTask] {
        var opened = 0
        return tasks.map { task in
            guard task.model?.trimmedNonEmpty == nil || task.effort?.trimmedNonEmpty == nil,
                  let id = task.id?.trimmedNonEmpty, isPlainSlug(id), opened < maximumTasks else { return task }
            opened += 1
            guard let text = read(path(home: home, taskID: id)) else { return task }
            let found = values(in: text)
            var filled = task
            if filled.model?.trimmedNonEmpty == nil { filled.model = found.model }
            if filled.effort?.trimmedNonEmpty == nil { filled.effort = found.effort }
            return filled
        }
    }

    static func isPlainSlug(_ id: String) -> Bool {
        id != "." && id != ".." && id.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil
    }

    /// A regular file's first `readLimit` bytes, as text.
    private static func read(_ url: URL) -> String? {
        let type = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
        guard type == .typeRegular, let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        // Lenient, as the brief reader is: the limit can cut a character.
        guard let data = (try? handle.read(upToCount: readLimit)) ?? nil else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}

enum VegapunkTime {
    /// An ISO-8601 instant, with or without fractional seconds.
    static func instant(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmedNonEmpty else { return nil }
        if let date = try? Date.ISO8601FormatStyle().parse(raw) { return date }
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(raw)
    }

    /// A bare day as local noon on that day. A day string means that day where
    /// the captain is, and noon keeps any time zone off the day's edges (the
    /// AGENTS.md rule for a `"YYYY-MM-DD"` value).
    static func day(_ raw: String?, calendar: Calendar) -> Date? {
        guard let raw = raw?.trimmedNonEmpty else { return nil }
        let parts = raw.prefix(10).split(separator: "-").map { Int($0) }
        guard parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2] else { return nil }
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }
}

extension String {
    /// The string trimmed of whitespace, or nil when nothing is left.
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
