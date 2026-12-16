// Grand Line - native macOS app.
//
// F24 of full review #3 §8: the `.glbackup` bundle, extended from
// hosts/snippets/keys/dictation to *everything* - tasks, the Notebook, the
// Sticky Board, Code Preview's snippets, and the Poneglyph vault - so moving
// to a new Mac is one file. `BackupData.swift` still owns the bundle type and
// the original four sections; this file owns the five new ones, because they
// are a different *kind* of section and mixing them would have doubled that
// file rather than extended it (GL-36's "split along the seam that already
// exists").
//
// ## Why these sections carry files, not models
//
// The four original sections re-serialise decoded models (`[Host]`,
// `[Snippet]`). Every store added since is a **directory of text files** with
// a `root: URL` and an `init(root:)` seam - tasks are YAML, notes are
// markdown, stickies are YAML, code snippets are the snippet text itself -
// and re-serialising those through their models would walk straight into the
// GL-01 failure with no symptom that AGENTS.md's "Stores, subprocesses and
// secrets" section spells out: a whole-file rewrite built from decoded values
// can only write the fields *this* build knows, so a record carrying one
// extra key from a newer build loses it on the very next write, across a
// restore whose entire purpose is two machines on two builds.
//
// Carrying the bytes verbatim cannot do that. It is also the only shape that
// round-trips a task's PNG attachment, a sticky's passthrough keys and the
// Code Preview tab-order file without this file knowing any of them exist.
// The price is that the diff is per-file rather than per-record, which is
// what `BackupStoreDiff` reports.
//
// ## Why the vault is sealed rather than exported
//
// `vault.enc.json` is already the encrypted form: the credential payloads are
// individually sealed under a key derived from the master password, and
// nothing in this file can read them. So the vault section is those bytes,
// copied. It is never decrypted on export, never re-wrapped, and never
// re-encrypted under some export password of its own - which would mean this
// code holding plaintext secrets in memory for the length of an export, for
// no gain over the encryption the file already carries.
//
// Two consequences worth stating rather than discovering:
//
//   - The restored vault needs the **master password it had on the old
//     machine**. Touch ID does not travel: `CredentialVaultKeyStore` holds
//     that key in this Mac's Keychain as `ThisDeviceOnly`, deliberately, and
//     a backup file that carried it would be the backdoor GL-25 exists to
//     prevent.
//   - A restore never merges two vaults. Merging encrypted records needs both
//     keys, and a backup import is not a place to be asking for two master
//     passwords - so an import onto a machine that already has a vault
//     refuses by default and needs its own explicit, destructive confirm.
//     See `BackupVaultArchive.Disposition`.
//
// ## Format version
//
// `GrandLineBackup.currentFormatVersion` went 1 -> 2 here, and that is a
// deliberate exception to that file's own "an optional field never needs a
// bump" rule. The rule is about *decodability*, and it still holds - a v1
// bundle decodes into this build with every new section `nil`, which is
// exactly what should happen and is asserted by
// `BackupStoreSectionsSelfTest.checkOldBundleStillImports`.
//
// The bump is about the other direction. An older build handed a v2 bundle
// would decode it happily, ignore five sections it has never heard of, and
// report a successful import of a file that carried the captain's entire
// task history and vault - a silent partial restore, which is GL-14's
// "unknown is never rendered as zero" wearing a different hat. Refusing with
// "update the app and try again" is the honest answer, and
// `GrandLineBackupFile.decode`'s existing version guard already produces it.

import Foundation

// MARK: - Which stores travel

/// The file-backed stores the bundle carries, in the order the Backup card
/// lists them.
///
/// Deliberately not "every directory under the sync root". What is left out
/// is stated in the UI rather than left to be noticed, and
/// `BackupCoverage` holds the one decision for every store under the data
/// root, so a new store cannot join the app without one (FR5-O-01).
enum BackupStoreSection: String, Codable, CaseIterable {
    case tasks
    case commandLibrary
    case notebook
    case stickyBoard
    case codeSnippets
    case readingList
    case readingListArticles
    case runbooks
    case schedules
    case dayPlans
    case devOpsProjects
    case whiteboards
    /// Optional: the recordings can be large, so they travel only when the
    /// Backup page's switch says so (`AppSettings.backupIncludesVoiceMemos`).
    case voiceMemos

    var title: String {
        switch self {
        case .tasks: return "Tasks, projects, follow-ups"
        case .commandLibrary: return "Command library"
        case .notebook: return "Notebook pages"
        case .stickyBoard: return "Sticky Board"
        case .codeSnippets: return "Code Preview snippets"
        case .readingList: return "Reading list"
        case .readingListArticles: return "Saved article text & highlights"
        case .runbooks: return "Runbooks & postmortems"
        case .schedules: return "Schedules"
        case .dayPlans: return "Day plans"
        case .devOpsProjects: return "DevOps Hub projects"
        case .whiteboards: return "Whiteboards"
        case .voiceMemos: return "Voice memo recordings"
        }
    }

    /// What a captain reading the Backup card needs to know about this row
    /// beyond its name - chiefly, what travels with it.
    var detail: String {
        switch self {
        case .tasks: return "active and completed tasks, projects, follow-ups, the activity log, task attachments, incidents, saved log investigations and crew conversations"
        case .commandLibrary: return "your commands, favourites and recent use"
        case .notebook: return "every markdown page, folders and all"
        case .stickyBoard: return "notes, colours and board positions"
        case .codeSnippets: return "the snippet text and the tab order"
        case .readingList: return "every saved link, its tags and whether it was read"
        case .readingListArticles: return "reader-mode text and the highlights you made"
        case .runbooks: return "every runbook and postmortem document"
        case .schedules: return "each schedule's command, timing and whether it is on, but not its run history"
        case .dayPlans: return "Plan my day's plans and Close the day's notes for the last month"
        case .devOpsProjects: return "the project list, each folder, port and dev server command, but not the folders themselves"
        case .whiteboards: return "every saved board as an Excalidraw file, with its name and the images on it"
        case .voiceMemos: return "the audio of each memo. The transcripts already travel with the Notebook"
        }
    }

    /// A section a backup carries only when the captain asks for it.
    var isOptional: Bool { self == .voiceMemos }
}

// MARK: - One store's files

/// A verbatim copy of one store's directory tree.
///
/// `files` is the payload; the other three fields exist so this type can never
/// describe a partial read as a complete one. GL-21's rule ("the directory
/// could not be enumerated" is not "the directory is empty") is the whole
/// reason `unreadable` is a field rather than an empty array, and GL-14 is why
/// `truncated` is not silent.
struct BackupFileArchive: Codable {

    struct Entry: Codable {
        /// Relative to the store's root, `/`-separated. Validated on both
        /// sides - see `BackupArchivePath.isSafe`.
        var path: String
        /// Base64, because a task attachment is a PNG and a sticky is UTF-8
        /// and one encoding has to cover both.
        var contentsBase64: String

        var byteCount: Int { Data(base64Encoded: contentsBase64)?.count ?? 0 }
    }

    var files: [Entry]

    /// True when the store's own root could not be listed at all. An importer
    /// must treat this as "no information", never as "the captain had nothing
    /// here" - the second reading is how a restore deletes a life's work.
    var unreadable: Bool

    /// True when `BackupArchiveLimits` stopped the walk early. The export
    /// still succeeds; it just says so (GL-14/GL-35).
    var truncated: Bool

    /// Bytes actually carried, so the Backup card can show a real size per
    /// row rather than a guess.
    var byteCount: Int

    init(files: [Entry], unreadable: Bool = false, truncated: Bool = false) {
        self.files = files
        self.unreadable = unreadable
        self.truncated = truncated
        self.byteCount = files.reduce(0) { $0 + $1.byteCount }
    }

    /// Hand-written so an archive written by a build that did not yet have
    /// `byteCount` still decodes (GL-01).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        files = try c.decodeIfPresent([Entry].self, forKey: .files) ?? []
        unreadable = try c.decodeIfPresent(Bool.self, forKey: .unreadable) ?? false
        truncated = try c.decodeIfPresent(Bool.self, forKey: .truncated) ?? false
        byteCount = try c.decodeIfPresent(Int.self, forKey: .byteCount)
            ?? files.reduce(0) { $0 + $1.byteCount }
    }

    static let empty = BackupFileArchive(files: [])
}

/// The caps (GL-35: nothing unbounded). Chosen so an ordinary captain never
/// meets them and a pathological directory cannot turn an export into an
/// out-of-memory crash.
enum BackupArchiveLimits {
    /// Per section. The Notebook's own ceiling is 2000 pages
    /// (`NotebookStore.maxPages`), so this clears every store's own limit.
    static let maxFilesPerSection = 5000
    /// Per section, in bytes. Tasks carry PNG attachments, which is the one
    /// section with a realistic path to size.
    static let maxBytesPerSection = 48 * 1024 * 1024
    /// Any single file larger than this is skipped rather than allowed to
    /// dominate the bundle - a 30MB screenshot pasted onto one task should not
    /// cost the other four sections their room.
    static let maxBytesPerFile = 8 * 1024 * 1024
}

/// Path validation, used on **both** sides on purpose.
///
/// On export it stops a symlink or a stray absolute path from smuggling
/// something outside the store's root into the bundle. On import it is the
/// load-bearing half: a `.glbackup` is a file that arrives from another
/// machine - GL-08's whole lesson is that the thing the captain did not type
/// is the delivery vector - and a section entry claiming
/// `../../../.ssh/authorized_keys` would otherwise be written there.
/// `NotebookStore.fileURL(for:)` makes exactly this check for exactly this
/// reason, and says so.
enum BackupArchivePath {

    static func isSafe(_ path: String) -> Bool {
        guard !path.isEmpty, path.utf8.count <= 1024 else { return false }
        guard !path.hasPrefix("/"), !path.hasPrefix("~") else { return false }
        // A backslash is a legal filename byte on this platform, which is
        // precisely why a path carrying one is not something any store here
        // writes and not something this should reconstruct.
        guard !path.contains("\\"), !path.contains("\0") else { return false }
        let parts = path.components(separatedBy: "/")
        guard parts.count <= 16 else { return false }
        for part in parts {
            if part.isEmpty || part == "." || part == ".." { return false }
            if part == ".git" { return false }
            if part.hasPrefix("..") { return false }
        }
        return true
    }

    /// The store-root-relative path of `url`, or `nil` when it escapes.
    /// Compared after `realpath(3)` resolution on the root, for the reason
    /// `CodeSandbox.realPath` exists: `resolvingSymlinksInPath` does not
    /// resolve `/var/folders`, so a prefix match against the unresolved form
    /// silently matches nothing.
    static func relative(of url: URL, under root: URL) -> String? {
        let rootPath = resolved(root)
        let filePath = resolved(url)
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard filePath.hasPrefix(prefix) else { return nil }
        let relative = String(filePath.dropFirst(prefix.count))
        return isSafe(relative) ? relative : nil
    }

    private static func resolved(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}

// MARK: - Where one section lives

/// One section's place on disk: a directory tree, or one file in a directory.
///
/// FR5-O-01 added sections that do not fit "a directory of its own".
/// `schedules.json` and `local-projects.json` are single files in the data
/// root, which holds everything else too, so a section for either names the
/// one file it may read and write. And the Command library lives *inside*
/// the tasks folder (as the Reading list and Runbooks do when `FM_SHIFT_DIR`
/// moves them), so the tasks section leaves out any other section's root
/// nested in its own - or those files would travel twice and a restore would
/// report them as "only on this Mac".
struct BackupSectionLocation {
    var root: URL
    /// When set, the section is this one file in `root` and nothing else.
    var onlyFile: String?
    /// Other sections' roots. Any of them nested inside `root` is skipped.
    var excluding: [URL]

    init(root: URL, onlyFile: String? = nil, excluding: [URL] = []) {
        self.root = root
        self.onlyFile = onlyFile
        self.excluding = excluding
    }

    /// The single file's own location, read as `root` + name.
    init(file: URL) {
        self.init(root: file.deletingLastPathComponent(), onlyFile: file.lastPathComponent)
    }

    /// The root-relative folders that belong to another section. Compared
    /// unresolved on purpose: the roots all come from the same override or
    /// the same clone, so they share a prefix as written, and a folder that
    /// does not exist yet cannot be resolved anyway.
    var excludedPrefixes: [String] {
        let base = root.standardizedFileURL.path
        let prefix = base.hasSuffix("/") ? base : base + "/"
        return excluding.compactMap { url in
            let path = url.standardizedFileURL.path
            guard path.hasPrefix(prefix) else { return nil }
            let relative = String(path.dropFirst(prefix.count))
            return relative.isEmpty ? nil : relative
        }
    }

    /// Whether a root-relative path belongs to this section.
    func owns(_ relative: String, excluded: [String]) -> Bool {
        if let onlyFile { return relative == onlyFile }
        return !excluded.contains { relative == $0 || relative.hasPrefix($0 + "/") }
    }
}

// MARK: - Reading a store off disk

enum BackupFileArchiveBuilder {

    /// Walks `root` and returns its files.
    ///
    /// The `unreadable` distinction is the point of this function existing at
    /// all rather than being four lines at the call site. A root that does not
    /// exist yet is genuinely empty - a captain who has never opened the
    /// Notebook has no notebook directory - and that is a real, correct empty
    /// archive. A root that exists and *refuses to enumerate* is unknown, and
    /// the two must not produce the same bytes.
    static func build(root: URL) -> BackupFileArchive {
        build(BackupSectionLocation(root: root))
    }

    static func build(_ location: BackupSectionLocation) -> BackupFileArchive {
        let root = location.root
        if let name = location.onlyFile { return buildOne(root.appendingPathComponent(name), named: name) }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDirectory) else {
            return .empty
        }
        guard isDirectory.boolValue else {
            AppLog.store.error("backup export: \(root.lastPathComponent, privacy: .public) is not a directory")
            return BackupFileArchive(files: [], unreadable: true)
        }
        guard let walker = fm.enumerator(at: root,
                                         includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                         options: [.skipsHiddenFiles]) else {
            AppLog.store.error("backup export: could not enumerate \(root.lastPathComponent, privacy: .public) (GL-21)")
            return BackupFileArchive(files: [], unreadable: true)
        }

        let excluded = location.excludedPrefixes
        var entries: [BackupFileArchive.Entry] = []
        var bytes = 0
        var truncated = false
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            guard let relative = BackupArchivePath.relative(of: url, under: root),
                  location.owns(relative, excluded: excluded) else { continue }
            let size = values?.fileSize ?? 0
            if size > BackupArchiveLimits.maxBytesPerFile {
                truncated = true
                continue
            }
            if entries.count >= BackupArchiveLimits.maxFilesPerSection
                || bytes + size > BackupArchiveLimits.maxBytesPerSection {
                truncated = true
                break
            }
            guard let data = try? Data(contentsOf: url) else {
                truncated = true
                continue
            }
            bytes += data.count
            entries.append(.init(path: relative, contentsBase64: data.base64EncodedString()))
        }
        // Sorted so two exports of an unchanged store produce byte-identical
        // bundles - which is what makes the checksum on the Backup card mean
        // anything, and what keeps a `.glbackup` in git from churning.
        entries.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return BackupFileArchive(files: entries, unreadable: false, truncated: truncated)
    }

    /// A one-file section. No file is an empty section, as for a folder that
    /// was never made; a file that is there and cannot be read is unknown.
    private static func buildOne(_ url: URL, named name: String) -> BackupFileArchive {
        guard FileManager.default.fileExists(atPath: url.path) else { return .empty }
        guard let data = try? Data(contentsOf: url) else {
            AppLog.store.error("backup export: could not read \(name, privacy: .public) (GL-21)")
            return BackupFileArchive(files: [], unreadable: true)
        }
        guard data.count <= BackupArchiveLimits.maxBytesPerFile else {
            return BackupFileArchive(files: [], unreadable: false, truncated: true)
        }
        return BackupFileArchive(files: [.init(path: name, contentsBase64: data.base64EncodedString())])
    }

    /// The store-root-relative paths `build` would carry, without reading a
    /// byte of any of them.
    ///
    /// The import diff needs these to report which files exist only on this
    /// Mac. Getting them from `build` would read and base64-encode the
    /// captain's entire notebook and every task attachment to produce a list
    /// of names - tens of megabytes of work, on the main thread, to render one
    /// line of the preview.
    ///
    /// `nil` means the root could not be listed, which is GL-21's distinction
    /// again: the caller must not report "no local-only files" when the truth
    /// is "no idea".
    static func listPaths(root: URL) -> [String]? {
        listPaths(BackupSectionLocation(root: root))
    }

    static func listPaths(_ location: BackupSectionLocation) -> [String]? {
        let root = location.root
        let fm = FileManager.default
        if let name = location.onlyFile {
            return fm.fileExists(atPath: root.appendingPathComponent(name).path) ? [name] : []
        }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDirectory) else { return [] }
        guard isDirectory.boolValue,
              let walker = fm.enumerator(at: root,
                                         includingPropertiesForKeys: [.isRegularFileKey],
                                         options: [.skipsHiddenFiles]) else { return nil }
        let excluded = location.excludedPrefixes
        var paths: [String] = []
        for case let url as URL in walker {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            guard let relative = BackupArchivePath.relative(of: url, under: root),
                  location.owns(relative, excluded: excluded) else { continue }
            paths.append(relative)
            if paths.count >= BackupArchiveLimits.maxFilesPerSection { break }
        }
        return paths
    }

    /// What `build` *would* carry, without reading or base64-ing a byte.
    ///
    /// The Settings card wants a file count and a size per row, and getting
    /// them by building the real archive would read and base64-encode every
    /// notebook page and every task attachment - tens of megabytes of work to
    /// render a label. This walks the same tree with the same exclusions, but
    /// asks the filesystem for sizes instead.
    ///
    /// It shares `build`'s skip rules deliberately: a row that says "42 files"
    /// and an export that carries 41 would be worse than no number at all.
    static func measure(root: URL) -> (files: Int, bytes: Int, unreadable: Bool) {
        measure(BackupSectionLocation(root: root))
    }

    static func measure(_ location: BackupSectionLocation) -> (files: Int, bytes: Int, unreadable: Bool) {
        let root = location.root
        let fm = FileManager.default
        if let name = location.onlyFile {
            let url = root.appendingPathComponent(name)
            guard fm.fileExists(atPath: url.path) else { return (0, 0, false) }
            guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { return (0, 0, true) }
            return size > BackupArchiveLimits.maxBytesPerFile ? (0, 0, false) : (1, size, false)
        }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: root.path, isDirectory: &isDirectory) else { return (0, 0, false) }
        guard isDirectory.boolValue,
              let walker = fm.enumerator(at: root,
                                         includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                         options: [.skipsHiddenFiles]) else {
            return (0, 0, true)
        }
        let excluded = location.excludedPrefixes
        var files = 0
        var bytes = 0
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else { continue }
            guard let relative = BackupArchivePath.relative(of: url, under: root),
                  location.owns(relative, excluded: excluded) else { continue }
            let size = values?.fileSize ?? 0
            if size > BackupArchiveLimits.maxBytesPerFile { continue }
            if files >= BackupArchiveLimits.maxFilesPerSection
                || bytes + size > BackupArchiveLimits.maxBytesPerSection { break }
            files += 1
            bytes += size
        }
        return (files, bytes, false)
    }
}

// MARK: - The vault, sealed

/// The Poneglyph vault's encrypted file, carried verbatim. See this file's
/// header for why it is copied rather than exported.
struct BackupVaultArchive: Codable {

    /// What an import is allowed to do with this section on the target
    /// machine. Resolved by `BackupVaultArchive.disposition(existingVaultAt:)`
    /// against the target's own disk, never carried in the bundle - a file
    /// from another machine does not get to decide it may overwrite a vault.
    enum Disposition: Equatable {
        /// No vault on this machine: writing the sealed file is additive and
        /// needs no more than the ordinary import confirm.
        case adopt
        /// The sealed bytes are identical to what is already here.
        case identical
        /// A different vault already exists. Refused unless the captain
        /// separately confirms replacing it - see `BackupUI`.
        case wouldReplace
    }

    var fileName: String
    /// The encrypted `vault.enc.json`, base64'd. Not readable by anything in
    /// this app without the master password.
    var sealedBase64: String
    /// Read out of the *envelope*, which is plaintext - the credential
    /// payloads are not. Carried so the Backup card and the import preview can
    /// say "7 credentials" without anyone unlocking anything.
    var credentialCount: Int
    /// The vault file's own format version, so a restore can say "this vault
    /// was written by a newer build" before it is ever unlocked.
    var vaultFormatVersion: Int
    /// Whether the sealed file carries a recovery-key wrap
    /// (`CredentialVaultRecovery`). Worth stating in the preview: a vault
    /// restored *without* one has exactly one door.
    var hasRecoveryKey: Bool

    var sealedData: Data? { Data(base64Encoded: sealedBase64) }

    init(fileName: String, sealedBase64: String, credentialCount: Int,
         vaultFormatVersion: Int, hasRecoveryKey: Bool) {
        self.fileName = fileName
        self.sealedBase64 = sealedBase64
        self.credentialCount = credentialCount
        self.vaultFormatVersion = vaultFormatVersion
        self.hasRecoveryKey = hasRecoveryKey
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fileName = try c.decodeIfPresent(String.self, forKey: .fileName) ?? CredentialVaultGitSync.vaultFileName
        sealedBase64 = try c.decode(String.self, forKey: .sealedBase64)
        credentialCount = try c.decodeIfPresent(Int.self, forKey: .credentialCount) ?? 0
        vaultFormatVersion = try c.decodeIfPresent(Int.self, forKey: .vaultFormatVersion) ?? 1
        hasRecoveryKey = try c.decodeIfPresent(Bool.self, forKey: .hasRecoveryKey) ?? false
    }

    /// Builds the section from a vault file on disk, or `nil` when there is no
    /// vault to carry.
    ///
    /// The envelope is decoded purely to count items and read the two flags.
    /// `CredentialVaultFile.items` is an array of `{id, payload}` where
    /// `payload` is the sealed bytes - decoding the envelope reveals how many
    /// credentials exist and nothing whatsoever about any of them.
    static func build(vaultFileURL url: URL) -> BackupVaultArchive? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        guard let envelope = try? JSONDecoder().decode(CredentialVaultFile.self, from: data) else {
            // GL-01: a vault file that will not decode is still the captain's
            // vault, and refusing to carry it would mean a "full move"
            // silently leaving the one irreplaceable store behind. It travels;
            // the count is what is unknown, and `-1` is how the preview says
            // so rather than showing a confident zero (GL-14).
            AppLog.store.error("backup export: the vault file did not decode - carrying it sealed with an unknown credential count")
            return BackupVaultArchive(fileName: url.lastPathComponent,
                                      sealedBase64: data.base64EncodedString(),
                                      credentialCount: -1,
                                      vaultFormatVersion: -1,
                                      hasRecoveryKey: false)
        }
        return BackupVaultArchive(fileName: url.lastPathComponent,
                                  sealedBase64: data.base64EncodedString(),
                                  credentialCount: envelope.items.count,
                                  vaultFormatVersion: envelope.formatVersion,
                                  hasRecoveryKey: envelope.recovery != nil)
    }

    /// What this section may do against the vault file at `url`.
    func disposition(existingVaultAt url: URL) -> Disposition {
        guard let existing = try? Data(contentsOf: url), !existing.isEmpty else { return .adopt }
        return existing == sealedData ? .identical : .wouldReplace
    }

    /// A one-line description for the preview. `-1` is the undecodable case
    /// above, and reads as unknown rather than as none.
    var summary: String {
        let count = credentialCount < 0
            ? "an unknown number of credentials"
            : "\(credentialCount) credential\(credentialCount == 1 ? "" : "s")"
        let recovery = hasRecoveryKey ? "with a recovery key" : "with no recovery key enrolled"
        return "\(count), still encrypted, \(recovery)"
    }
}

// MARK: - The new sections, assembled

/// The file sections as one optional field on `GrandLineBackup`, so the
/// whole of F24 is one `decodeIfPresent` away from a v1 bundle. Every field
/// FR5-O-01 added is optional in the same way, so a v2 bundle (which has
/// none of them) decodes with each one `nil` and restores what it carries.
struct BackupStoreArchives: Codable {
    var tasks: BackupFileArchive?
    var notebook: BackupFileArchive?
    var stickyBoard: BackupFileArchive?
    var codeSnippets: BackupFileArchive?
    var vault: BackupVaultArchive?
    // FR5-O-01.
    var commandLibrary: BackupFileArchive?
    var readingList: BackupFileArchive?
    var readingListArticles: BackupFileArchive?
    var runbooks: BackupFileArchive?
    var schedules: BackupFileArchive?
    var dayPlans: BackupFileArchive?
    var devOpsProjects: BackupFileArchive?
    var whiteboards: BackupFileArchive?
    var voiceMemos: BackupFileArchive?

    init(tasks: BackupFileArchive? = nil, notebook: BackupFileArchive? = nil,
         stickyBoard: BackupFileArchive? = nil, codeSnippets: BackupFileArchive? = nil,
         vault: BackupVaultArchive? = nil) {
        self.tasks = tasks
        self.notebook = notebook
        self.stickyBoard = stickyBoard
        self.codeSnippets = codeSnippets
        self.vault = vault
    }

    func archive(for section: BackupStoreSection) -> BackupFileArchive? {
        switch section {
        case .tasks: return tasks
        case .notebook: return notebook
        case .stickyBoard: return stickyBoard
        case .codeSnippets: return codeSnippets
        case .commandLibrary: return commandLibrary
        case .readingList: return readingList
        case .readingListArticles: return readingListArticles
        case .runbooks: return runbooks
        case .schedules: return schedules
        case .dayPlans: return dayPlans
        case .devOpsProjects: return devOpsProjects
        case .whiteboards: return whiteboards
        case .voiceMemos: return voiceMemos
        }
    }

    mutating func set(_ archive: BackupFileArchive?, for section: BackupStoreSection) {
        switch section {
        case .tasks: tasks = archive
        case .notebook: notebook = archive
        case .stickyBoard: stickyBoard = archive
        case .codeSnippets: codeSnippets = archive
        case .commandLibrary: commandLibrary = archive
        case .readingList: readingList = archive
        case .readingListArticles: readingListArticles = archive
        case .runbooks: runbooks = archive
        case .schedules: schedules = archive
        case .dayPlans: dayPlans = archive
        case .devOpsProjects: devOpsProjects = archive
        case .whiteboards: whiteboards = archive
        case .voiceMemos: voiceMemos = archive
        }
    }

    /// Where each section's files live on *this* machine. Taken from the live
    /// store instances, or from each store's own static resolver where the
    /// store has one, rather than re-derived, so this file never grows a
    /// second copy of the `FM_*`-override root resolution every store already
    /// owns (the `CommandLibraryStore` lesson in AGENTS.md).
    struct Roots {
        var tasks: URL
        var notebook: URL
        var stickyBoard: URL
        var codeSnippets: URL
        var vaultFile: URL
        var commandLibrary: URL
        var readingList: URL
        var readingListArticles: URL
        var runbooks: URL
        var schedulesFile: URL
        var dayPlans: URL
        var devOpsProjectsFile: URL
        var voiceMemos: URL
        var whiteboards: URL

        func location(for section: BackupStoreSection) -> BackupSectionLocation {
            switch section {
            case .tasks:
                // The Command library always lives in here, and the Reading
                // list and Runbooks do too when `FM_SHIFT_DIR` moves them.
                return BackupSectionLocation(root: tasks, excluding: [commandLibrary, readingList, runbooks])
            case .notebook: return BackupSectionLocation(root: notebook)
            case .stickyBoard: return BackupSectionLocation(root: stickyBoard)
            case .codeSnippets: return BackupSectionLocation(root: codeSnippets)
            case .commandLibrary: return BackupSectionLocation(root: commandLibrary)
            case .readingList: return BackupSectionLocation(root: readingList)
            case .readingListArticles: return BackupSectionLocation(root: readingListArticles)
            case .runbooks: return BackupSectionLocation(root: runbooks)
            case .schedules: return BackupSectionLocation(file: schedulesFile)
            case .dayPlans: return BackupSectionLocation(root: dayPlans)
            case .devOpsProjects: return BackupSectionLocation(file: devOpsProjectsFile)
            // The trash holds boards whose Undo offer is still open, or that
            // a crash left behind; neither is a board to carry. The list's
            // pictures (`thumbs/`) are drawn again from the boards, so they
            // are not carried either. Nor is the git sync's record of what
            // this Mac last agreed with the config repository: on another Mac
            // it would describe a clone that Mac does not have.
            case .whiteboards:
                return BackupSectionLocation(root: whiteboards, excluding: [
                    whiteboards.appendingPathComponent("trash", isDirectory: true),
                    whiteboards.appendingPathComponent(WhiteboardBoardStore.thumbsFolderName, isDirectory: true),
                    whiteboards.appendingPathComponent(WhiteboardGitSync.stateFileName),
                    whiteboards.appendingPathComponent(WhiteboardGitSync.unreadableStateFileName),
                ])
            case .voiceMemos: return BackupSectionLocation(root: voiceMemos)
            }
        }

        func root(for section: BackupStoreSection) -> URL { location(for: section).root }
    }

    /// `includeVoiceMemos` is the Backup page's switch. Off, the section is
    /// left out of the bundle entirely (`nil`), which the import preview
    /// reads as "this bundle does not carry it" rather than as "no memos".
    static func build(roots: Roots, includeVoiceMemos: Bool = false) -> BackupStoreArchives {
        var archives = BackupStoreArchives(vault: BackupVaultArchive.build(vaultFileURL: roots.vaultFile))
        for section in BackupStoreSection.allCases where !section.isOptional || includeVoiceMemos {
            archives.set(BackupFileArchiveBuilder.build(roots.location(for: section)), for: section)
        }
        return archives
    }

    var totalByteCount: Int {
        BackupStoreSection.allCases.reduce(0) { $0 + (archive(for: $1)?.byteCount ?? 0) }
            + (vault?.sealedData?.count ?? 0)
    }
}

// MARK: - The diff

/// One section's comparison against what is on this machine. Counts only -
/// the per-file listing would be thousands of lines for a real notebook, and
/// the confirm sheet already scrolls.
struct BackupStoreDiffRow {
    var section: BackupStoreSection
    var newFiles: [String]
    var changedFiles: [String]
    var unchangedFiles: [String]
    /// Files on this machine that the bundle does not carry. Listed, never
    /// touched: an import is a merge, so these survive. Saying so is the
    /// difference between the captain trusting the restore and wondering.
    var localOnlyFiles: [String]
    /// The bundle said this section could not be read on the exporting
    /// machine. Nothing is applied (GL-21).
    var sourceUnreadable: Bool
    /// The bundle said this section hit `BackupArchiveLimits`.
    var sourceTruncated: Bool
    /// Entries refused by `BackupArchivePath.isSafe` - a tampered bundle
    /// trying to write outside the store's root.
    var rejectedPaths: [String]

    var willWriteCount: Int { newFiles.count + changedFiles.count }

    var summaryLine: String {
        if sourceUnreadable {
            return "\(section.title): not readable on the machine that exported this - nothing will be applied."
        }
        var line = "\(section.title): \(newFiles.count) new, \(changedFiles.count) changed, \(unchangedFiles.count) unchanged"
        if !localOnlyFiles.isEmpty { line += ", \(localOnlyFiles.count) kept (only on this Mac)" }
        if sourceTruncated { line += " \u{26A0} the export hit its size limit and is incomplete" }
        if !rejectedPaths.isEmpty { line += " \u{26A0} \(CountWords.counted(rejectedPaths.count, "unsafe path")) REFUSED" }
        return line + "."
    }
}

enum BackupStoreImport {

    struct Preview {
        var rows: [BackupStoreDiffRow]
        /// `nil` when the bundle carries no vault section at all.
        var vault: VaultRow?

        struct VaultRow {
            var archive: BackupVaultArchive
            var disposition: BackupVaultArchive.Disposition
        }

        var totalFilesToWrite: Int { rows.reduce(0) { $0 + $1.willWriteCount } }
        var hasAnything: Bool { !rows.isEmpty || vault != nil }
    }

    /// A real comparison against this machine's own files - byte-for-byte, so
    /// "unchanged" means unchanged rather than "same size".
    static func diff(_ archives: BackupStoreArchives, roots: BackupStoreArchives.Roots) -> Preview {
        var rows: [BackupStoreDiffRow] = []
        for section in BackupStoreSection.allCases {
            guard let archive = archives.archive(for: section) else { continue }
            rows.append(diff(archive, section: section, location: roots.location(for: section)))
        }
        let vaultRow = archives.vault.map {
            Preview.VaultRow(archive: $0, disposition: $0.disposition(existingVaultAt: roots.vaultFile))
        }
        return Preview(rows: rows, vault: vaultRow)
    }

    static func diff(_ archive: BackupFileArchive, section: BackupStoreSection, root: URL) -> BackupStoreDiffRow {
        diff(archive, section: section, location: BackupSectionLocation(root: root))
    }

    static func diff(_ archive: BackupFileArchive, section: BackupStoreSection,
                     location: BackupSectionLocation) -> BackupStoreDiffRow {
        let root = location.root
        var row = BackupStoreDiffRow(section: section, newFiles: [], changedFiles: [], unchangedFiles: [],
                                     localOnlyFiles: [], sourceUnreadable: archive.unreadable,
                                     sourceTruncated: archive.truncated, rejectedPaths: [])
        guard !archive.unreadable else { return row }

        var bundlePaths: Set<String> = []
        for entry in archive.files {
            // A one-file section may write that one file and nothing else:
            // `schedules.json` sits in the data root beside every other
            // store, and a tampered bundle must not use it to reach them.
            guard BackupArchivePath.isSafe(entry.path),
                  location.onlyFile == nil || entry.path == location.onlyFile else {
                row.rejectedPaths.append(entry.path)
                AppLog.store.error("backup import: refused unsafe archive path in \(section.rawValue, privacy: .public)")
                continue
            }
            bundlePaths.insert(entry.path)
            let target = root.appendingPathComponent(entry.path)
            let incoming = Data(base64Encoded: entry.contentsBase64)
            if let existing = try? Data(contentsOf: target) {
                if existing == incoming {
                    row.unchangedFiles.append(entry.path)
                } else {
                    row.changedFiles.append(entry.path)
                }
            } else {
                row.newFiles.append(entry.path)
            }
        }

        if let localPaths = BackupFileArchiveBuilder.listPaths(location) {
            row.localOnlyFiles = localPaths.filter { !bundlePaths.contains($0) }.sorted()
        }
        return row
    }

    /// Writes the previously-previewed files.
    ///
    /// A merge, never an overwrite (GL-21, and the mockup's "0 deleted"): new
    /// and changed files are written, unchanged ones are skipped, and a file
    /// that exists only on this machine is left exactly where it is. Nothing
    /// in this function deletes anything.
    ///
    /// Returns what it actually wrote, so the toast reports the write rather
    /// than the intention (GL-10: no silent `try?` - a failure is reported and
    /// counted, never swallowed).
    @discardableResult
    static func apply(_ preview: Preview, archives: BackupStoreArchives,
                      roots: BackupStoreArchives.Roots) -> (written: Int, failed: Int) {
        var written = 0
        var failed = 0
        for row in preview.rows {
            guard !row.sourceUnreadable else { continue }
            guard let archive = archives.archive(for: row.section) else { continue }
            let location = roots.location(for: row.section)
            let root = location.root
            let wanted = Set(row.newFiles).union(row.changedFiles)
            for entry in archive.files where wanted.contains(entry.path) {
                guard BackupArchivePath.isSafe(entry.path),
                      location.onlyFile == nil || entry.path == location.onlyFile,
                      let data = Data(base64Encoded: entry.contentsBase64) else {
                    failed += 1
                    continue
                }
                let target = root.appendingPathComponent(entry.path)
                do {
                    // SEC-04 (full review): on a fresh machine this restore is
                    // the first write into these trees, so whatever mode it
                    // leaves is the mode they keep until the owning store next
                    // writes. Without `sensitive:` that was 0755 directories
                    // and 0644 files - notebook pages and task text readable
                    // by any other local account.
                    try AtomicWrite.data(data, to: target, sensitive: true)
                    written += 1
                } catch {
                    failed += 1
                    PersistenceFailureReporter.report(what: "backup restore (\(row.section.rawValue))", path: target.path, error: error)
                }
            }
        }
        return (written, failed)
    }

    /// The vault half, kept separate from `apply` because it is the one
    /// section whose write can destroy something irreplaceable - so it takes
    /// an explicit `allowReplace` the caller can only pass after its own
    /// confirm, rather than riding the same boolean as a sticky note.
    @discardableResult
    static func applyVault(_ row: Preview.VaultRow, to url: URL, allowReplace: Bool) -> Bool {
        switch row.disposition {
        case .identical:
            return false
        case .wouldReplace where !allowReplace:
            AppLog.store.error("backup restore: vault section skipped - a different vault already exists here")
            return false
        case .adopt, .wouldReplace:
            guard let data = row.archive.sealedData else { return false }
            do {
                // `sensitive:` for the same reason the vault store's own write
                // uses it - this is credential material, even sealed.
                try AtomicWrite.data(data, to: url, sensitive: true)
                AppLog.store.info("backup restore: vault file written (\(data.count, privacy: .public) bytes, still sealed)")
                return true
            } catch {
                PersistenceFailureReporter.report(what: "backup restore (vault)", path: url.path, error: error)
                return false
            }
        }
    }
}
