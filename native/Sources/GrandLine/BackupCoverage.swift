// Grand Line - native macOS app.
//
// FR5-O-01 of full review 5: what a backup carries, for every store.
//
// The Backup page used to open with "Write everything Grand Line knows to one
// file" while the bundle left out the Reading list, Runbooks, the Command
// library, schedules, day plans, DevOps Hub's projects, saved articles and
// voice memos. The list under it named one exclusion, so it read as complete.
//
// This file is the one answer to "is this in a backup?". Every module the app
// keeps data for is listed here with one of five answers, and the Backup page
// renders this table rather than its own copy of it:
//
//   - **Included**: a `.glbackup` section carries it.
//   - **Optional**: a section carries it when the captain turns it on.
//   - **Sealed**: the vault, carried still encrypted.
//   - **Kept by git sync**: the data lives in a git repository of its own,
//     which is the copy.
//   - **Not included**: left out on purpose, with the reason.
//
// Each module names the folders or files it keeps under the app's data root
// (or under `GrandLineDocs/` in the config repository's clone).
// `ReviewFR5OtherSelfTest` scans the sources for every name a store resolves
// under `AppPaths.dataRoot()` and every synced `...Subpath`, and fails by name
// when one has no module here. So a new store cannot ship without a backup
// decision, and the page cannot drift from the bundle.

import Foundation

enum BackupCoverage {

    enum Status: String {
        case included = "Included"
        case optional = "Optional"
        case sealed = "Sealed"
        case gitSync = "Kept by git sync"
        case notIncluded = "Not included"
    }

    struct Module {
        /// Stable, for the page to attach live counts to a row.
        let id: String
        let title: String
        let status: Status
        /// What travels, or why it does not. A sentence fragment for a
        /// section's row (the page adds the measured size), a full sentence
        /// for the rest.
        let detail: String
        /// The section that carries it, when one does.
        let section: BackupStoreSection?
        /// Where it lives: a name directly under the data root, or a path in
        /// the config repository's clone (`GrandLineDocs/...`).
        let storage: [String]
    }

    static let modules: [Module] = included + kept + notIncluded

    private static let included: [Module] = [
        Module(id: "hosts", title: "Hosts, SSH keys, jump hosts", status: .included,
               detail: "the metadata for the keys they reference. Private key material never leaves the Keychain.",
               section: nil, storage: ["hosts.json", "keys.json"]),
        Module(id: "snippets", title: "Command snippets & dictation", status: .included,
               detail: "the dictation vocabulary and shortcut, and the preferences on these pages. "
                   + "Dictation's transcript history stays on this Mac.",
               section: nil, storage: ["snippets.json", "dictation"]),
    ] + BackupStoreSection.allCases.map { section in
        Module(id: section.rawValue, title: section.title, status: section.isOptional ? .optional : .included,
               detail: section.detail, section: section, storage: storage(of: section))
    } + [
        Module(id: "vault", title: "Poneglyph vault", status: .sealed,
               detail: "Carried still encrypted.", section: nil,
               storage: ["grand-line-vault", "grand-line-vault-backup"]),
    ]

    private static let kept: [Module] = [
        Module(id: "configRepository", title: "Config repository", status: .gitSync,
               detail: "With a config repository set up, git sync also keeps Tasks, the Command library, the Notebook, "
                   + "the Sticky Board, Code Preview, the Reading list, Runbooks and Whiteboards on GitHub. "
                   + "A backup carries them either way.",
               section: nil, storage: ["shift-repo"]),
        Module(id: "dotfiles", title: "Dotfiles", status: .gitSync,
               detail: "Your dotfiles repository is the copy. Grand Line only commits to it.",
               section: nil, storage: ["dotfiles", "home"]),
        Module(id: "playbook", title: "DevOps Playbook", status: .gitSync,
               detail: "A clone of the playbook repository. A new Mac clones it again.",
               section: nil, storage: ["docs"]),
        Module(id: "githubSync", title: "GitHub Sync repositories", status: .gitSync,
               detail: "Clones of your repositories. A new Mac fetches them again.",
               section: nil, storage: ["github-sync-repos"]),
    ]

    private static let notIncluded: [Module] = [
        Module(id: "scratchpad", title: "Scratchpad", status: .notIncluded,
               detail: "The calculator's working pad. Copy anything worth keeping into a note.",
               section: nil, storage: ["scratchpad.json"]),
        Module(id: "scheduleHistory", title: "Schedule run history", status: .notIncluded,
               detail: "The log of each run on this Mac. The schedules themselves travel.",
               section: nil, storage: ["schedule-history"]),
        Module(id: "expiry", title: "Expiry reminders' last check", status: .notIncluded,
               detail: "Rebuilt by the next check. The tasks it filed travel with Tasks.",
               section: nil, storage: ["expiry-reminders"]),
        Module(id: "fleetLog", title: "Fleet log", status: .notIncluded,
               detail: "This Mac's record of what its agents did. It describes this machine, not your work.",
               section: nil, storage: ["fleet-log"]),
        Module(id: "vegapunkDrafts", title: "Vegapunk drafts", status: .notIncluded,
               detail: "Picks and words on a card not yet sent. What was sent lives in firstmate's backlog.",
               section: nil, storage: ["vegapunk"]),
        Module(id: "clipboard", title: "Clipboard history", status: .notIncluded,
               detail: "Sealed with a key in this Mac's Keychain, so no other Mac could open it.",
               section: nil, storage: ["clipboard-history.sealed"]),
        Module(id: "whisper", title: "Dictation model", status: .notIncluded,
               detail: "A downloaded speech model. A new Mac downloads it again.",
               section: nil, storage: ["whisper"]),
        Module(id: "session", title: "Terminal scrollback & session state", status: .notIncluded,
               detail: "Deliberately left out. Scrollback is machine-specific, and what was on a terminal is not "
                   + "configuration - a restore should not reopen someone else's session.",
               section: nil, storage: ["session-restore.json"]),
        Module(id: "caches", title: "Caches and working files", status: .notIncluded,
               detail: "Rebuilt when needed: the Spotlight index's ledger, web content rules, the crew's and "
                   + "SRE Lead's working folders, and the lock that keeps one copy of the app running.",
               section: nil,
               // `shift` is the pre-git tasks folder, migrated at launch;
               // `projects`, `ssh-config` and `dotfiles` under the data root
               // exist only in a test or tour process.
               storage: ["instance.lock", "spotlight-ledger.json", "webkit-content-rules", "sre-lead",
                         "straw-hat", "ssh-config", "projects", "shift"]),
    ]

    /// Where a section's files live, as the guard names them.
    static func storage(of section: BackupStoreSection) -> [String] {
        switch section {
        case .tasks: return ["GrandLineDocs/personal-tasks"]
        case .commandLibrary: return ["GrandLineDocs/personal-tasks/commands"]
        case .notebook: return ["GrandLineDocs/notebook"]
        case .stickyBoard: return ["GrandLineDocs/sticky-board"]
        case .codeSnippets: return ["GrandLineDocs/code-snippets"]
        case .readingList: return ["GrandLineDocs/reading-list"]
        case .readingListArticles: return ["reading-list-articles"]
        case .runbooks: return ["GrandLineDocs/runbooks"]
        case .schedules: return ["schedules.json"]
        case .dayPlans: return ["day-plan"]
        case .devOpsProjects: return ["local-projects.json"]
        // The local folder, and its mirror in the config repository's clone.
        case .whiteboards: return [WhiteboardBoardStore.folderName, "GrandLineDocs/whiteboards"]
        case .voiceMemos: return ["voice-memos"]
        }
    }

    /// The module that keeps `name`, if any.
    static func module(storing name: String) -> Module? {
        modules.first { $0.storage.contains(name) }
    }

    /// The page's opening sentence. It says what a backup is for, and leaves
    /// "what is in it" to the list, which is the only complete answer.
    static let heroSentence = "Write your work to one file, or merge one in from another Mac. "
        + "The list says what a backup carries and what it leaves out. A restore always previews and never deletes."
}
