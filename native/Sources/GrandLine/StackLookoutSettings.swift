// Grand Line - native macOS app.
//
// What the Stack Lookout tab remembers, in the app's own preference store
// (`AppDefaults.store`, the same one Settings writes): the checkout folder,
// the Node and Terraform locations, the project list, the last selection and
// whether the first-run hint was dismissed.
//
// **Only paths and names.** A project entry is a display name, the path of
// its `lookout.profile.yaml` and one switch. No endpoint, no variable value
// and no credential is ever stored here: the profile is read again on every
// use, so it stays the one place a project's settings live, and the collector
// never sees the captain's own AWS settings at all (`StackLookoutCollector`).
//
// One shared instance (GL-23): every open Stack Lookout tab reads and edits
// the same list, and a change posts `didChange` so each tab rebuilds its
// dropdown.

import Foundation

/// One project in the dropdown that is the captain's own, not a sample.
struct StackLookoutProject: Codable, Equatable {
    /// A UUID string. The page's project id is `project:<id>`.
    let id: String
    /// What the dropdown shows. Starts as the profile's own name.
    var name: String
    var profilePath: String
    /// Off by default. On, a profile whose emulator endpoint is not on this
    /// Mac may still be collected, after a warning each time. The profile
    /// format has no field for this (its schema refuses unknown keys), so it
    /// is Grand Line's own per-project switch, passed to the collector as its
    /// documented `--allow-remote-endpoint` flag.
    var allowsRemoteEndpoint: Bool

    init(id: String = UUID().uuidString, name: String, profilePath: String, allowsRemoteEndpoint: Bool = false) {
        self.id = id
        self.name = name
        self.profilePath = profilePath
        self.allowsRemoteEndpoint = allowsRemoteEndpoint
    }

    private enum CodingKeys: String, CodingKey { case id, name, profilePath, allowsRemoteEndpoint }

    /// GL-01: every field after the first release is `decodeIfPresent`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        profilePath = try c.decode(String.self, forKey: .profilePath)
        allowsRemoteEndpoint = try c.decodeIfPresent(Bool.self, forKey: .allowsRemoteEndpoint) ?? false
    }

    var profileURL: URL { URL(fileURLWithPath: (profilePath as NSString).expandingTildeInPath) }
}

final class StackLookoutSettings {

    static let shared = StackLookoutSettings()

    /// Posted on the main thread after any change.
    static let didChange = Notification.Name("com.manjesh.grandline.stackLookout.settingsDidChange")

    private enum Keys {
        static let checkoutPath = "fm.stackLookout.checkoutPath"
        static let nodePath = "fm.stackLookout.nodePath"
        static let terraformPath = "fm.stackLookout.terraformPath"
        static let projects = "fm.stackLookout.projects"
        static let lastEntry = "fm.stackLookout.lastEntry"
        static let lastSnapshot = "fm.stackLookout.lastSnapshot"
        static let hintDismissed = "fm.stackLookout.hintDismissed"
    }

    private let defaults: UserDefaults
    private(set) var projects: [StackLookoutProject]

    init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
        projects = Self.decodeProjects(defaults.data(forKey: Keys.projects), defaults: defaults)
    }

    // MARK: Locations

    /// The Stack Lookout checkout, as the captain chose or typed it.
    var checkoutPath: String? {
        get { nonEmpty(defaults.string(forKey: Keys.checkoutPath)) }
        set { setString(newValue, forKey: Keys.checkoutPath) }
    }

    /// Node, when the captain set it. Nil means "find it".
    var nodePath: String? {
        get { nonEmpty(defaults.string(forKey: Keys.nodePath)) }
        set { setString(newValue, forKey: Keys.nodePath) }
    }

    /// Terraform (or OpenTofu), when the captain set it. Nil means "find it".
    var terraformPath: String? {
        get { nonEmpty(defaults.string(forKey: Keys.terraformPath)) }
        set { setString(newValue, forKey: Keys.terraformPath) }
    }

    // MARK: Projects

    enum AddError: Error, Equatable {
        case alreadyListed(name: String)
    }

    /// Adds a project for an already-checked profile, named after it.
    @discardableResult
    func add(profileURL: URL, profile: StackLookoutProfile) -> Result<StackLookoutProject, AddError> {
        let path = profileURL.standardizedFileURL.path
        if let existing = projects.first(where: { $0.profileURL.standardizedFileURL.path == path }) {
            return .failure(.alreadyListed(name: existing.name))
        }
        let project = StackLookoutProject(name: profile.name, profilePath: path)
        projects.append(project)
        saveProjects()
        return .success(project)
    }

    func rename(id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = projects.firstIndex(where: { $0.id == id }),
              projects[index].name != trimmed else { return }
        projects[index].name = trimmed
        saveProjects()
    }

    func setAllowsRemoteEndpoint(id: String, _ allows: Bool) {
        guard let index = projects.firstIndex(where: { $0.id == id }),
              projects[index].allowsRemoteEndpoint != allows else { return }
        projects[index].allowsRemoteEndpoint = allows
        saveProjects()
    }

    /// Forgets the project. Its profile and its folder are not touched.
    func remove(id: String) {
        guard projects.contains(where: { $0.id == id }) else { return }
        projects.removeAll { $0.id == id }
        if lastEntryID == StackLookoutEntry.projectEntryID(id) { setLastSelection(entryID: nil, snapshotID: nil) }
        saveProjects()
    }

    func project(id: String) -> StackLookoutProject? { projects.first { $0.id == id } }

    /// The settings sheet's Save: the whole edited list at once. A removed
    /// selection is forgotten, as `remove` does.
    func replaceProjects(_ edited: [StackLookoutProject]) {
        guard edited != projects else { return }
        let kept = Set(edited.map { StackLookoutEntry.projectEntryID($0.id) })
        if let last = lastEntryID, last.hasPrefix("project:"), !kept.contains(last) {
            setLastSelection(entryID: nil, snapshotID: nil)
        }
        projects = edited
        saveProjects()
    }

    // MARK: Selection and hint

    var lastEntryID: String? { nonEmpty(defaults.string(forKey: Keys.lastEntry)) }
    var lastSnapshotID: String? { nonEmpty(defaults.string(forKey: Keys.lastSnapshot)) }

    func setLastSelection(entryID: String?, snapshotID: String?) {
        guard entryID != lastEntryID || snapshotID != lastSnapshotID else { return }
        defaults.set(entryID, forKey: Keys.lastEntry)
        defaults.set(snapshotID, forKey: Keys.lastSnapshot)
    }

    var hintDismissed: Bool {
        get { defaults.bool(forKey: Keys.hintDismissed) }
        set {
            guard newValue != hintDismissed else { return }
            defaults.set(newValue, forKey: Keys.hintDismissed)
            changed()
        }
    }

    // MARK: Storage

    private func saveProjects() {
        do {
            defaults.set(try JSONEncoder().encode(projects), forKey: Keys.projects)
        } catch {
            // GL-11: say so before carrying on with the in-memory list.
            AppLog.ui.error("Stack Lookout: the project list could not be encoded: \(error.localizedDescription, privacy: .public)")
        }
        changed()
    }

    /// GL-01: an undecodable list is logged, never read as an empty one that
    /// the next save would then write over. The bytes stay under a backup key.
    private static func decodeProjects(_ data: Data?, defaults: UserDefaults) -> [StackLookoutProject] {
        guard let data else { return [] }
        do {
            return try JSONDecoder().decode([StackLookoutProject].self, from: data)
        } catch {
            AppLog.ui.error("Stack Lookout: the saved project list could not be read: \(error.localizedDescription, privacy: .public)")
            defaults.set(data, forKey: Keys.projects + ".unreadable")
            return []
        }
    }

    private func setString(_ value: String?, forKey key: String) {
        let trimmed = nonEmpty(value?.trimmingCharacters(in: .whitespacesAndNewlines))
        guard trimmed != nonEmpty(defaults.string(forKey: key)) else { return }
        defaults.set(trimmed, forKey: key)
        changed()
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private func changed() {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: Self.didChange, object: self)
        } else {
            DispatchQueue.main.async { NotificationCenter.default.post(name: Self.didChange, object: self) }
        }
    }
}
