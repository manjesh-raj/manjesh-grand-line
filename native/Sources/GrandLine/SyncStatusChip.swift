import AppKit

// FA-UX-03 of the 2026-12-23 full-app review: one way to say where things
// are saved.
//
// Before this, five phrases described the same fact. The Notebook said "saved
// on this machine", the Whiteboard "Saved on this Mac", Secrets "local only",
// Settings "Stored locally", and with sync on four pages said "synced to
// <repo>", naming a repository only its owner recognises. Tasks had a pill of
// its own with a sixth set of words.
//
// Now every page that keeps the captain's things in a synced store says it in
// the toolbar's own three words (FA-UX-02): "On this Mac", "Synced" and
// "Sync problem", with "Syncing…" while a change is on its way. The words come
// from one mapping (`SyncChipLook.of`), the page reports its store's state
// (`WorkspaceSyncStatusProviding`), and the shell draws one `SyncStatusChip`
// on the page's header line. A click opens the toolbar's sync panel, except
// where the page has something better to offer (Tasks' conflict resolver).

/// A store's sync, in the terms every page shares.
enum SyncChipInput: Equatable, Sendable {
    /// No clone to sync with: everything stays on this Mac.
    case notSetUp
    /// Set up, and nothing measured yet. Never drawn as synced (GL-14).
    case checking
    case synced
    /// A change saved here and on its way, or a pass running.
    case pending
    /// GitHub could not be reached. Saved here, and it syncs later.
    case offline(String)
    case failed(String)
    /// A merge that waits on the captain (Tasks' conflict).
    case needsChoice(String)

    /// Four of the stores start at "synced" before any pass has run. The
    /// shared pass is what measures them all, so while it has not reported
    /// yet this launch, their "synced" is only a default (GL-14).
    func confirmed(by activity: SyncActivity.Snapshot) -> SyncChipInput {
        guard self == .synced, activity.phase == .checking else { return self }
        return .checking
    }
}

/// What the chip shows for one `SyncChipInput`.
struct SyncChipLook: Equatable {
    let word: SyncActivity.Word
    let text: String
    let tint: HelmTint
    /// A dot and a word for a state nothing is wrong with, a capsule for the
    /// rest (UI-19's rule, kept from the Tasks pill).
    let style: HelmStatusPill.Style
    let toolTip: String

    /// The one mapping. `nil` while nothing has been measured, so a page never
    /// claims "Synced" before a pass has said so.
    static func of(_ input: SyncChipInput,
                   profile: WorkspaceProfile? = AppSettings.shared.workspaceProfile) -> SyncChipLook? {
        let destination = ConfigRepoWording.destination(profile: profile)
        switch input {
        case .checking:
            return nil
        case .notSetUp:
            return SyncChipLook(word: .onThisMac, text: SyncActivity.Word.onThisMac.text, tint: .neutral,
                                style: .dotWord, toolTip: "Saved on this Mac only. Nothing is copied anywhere else.")
        case .synced:
            return SyncChipLook(word: .synced, text: SyncActivity.Word.synced.text, tint: .good, style: .dotWord,
                                toolTip: "Saved on this Mac and copied to \(destination).")
        case .pending:
            return SyncChipLook(word: .synced, text: "Syncing\u{2026}", tint: .info, style: .pill,
                                toolTip: "Saved on this Mac. The change goes to \(destination) in a few seconds.")
        case .offline(let reason):
            // UI-19: a network failure is not an alarm. Everything is saved
            // here, which is what "On this Mac" says.
            return SyncChipLook(word: .onThisMac, text: SyncActivity.Word.onThisMac.text, tint: .neutral,
                                style: .pill,
                                toolTip: "Offline. Saved on this Mac, and it syncs when GitHub can be reached.\n\n\(reason)")
        case .failed(let reason) where isOffline(reason):
            return of(.offline(reason), profile: profile)
        case .failed(let reason), .needsChoice(let reason):
            return SyncChipLook(word: .problem, text: SyncActivity.Word.problem.text, tint: .critical, style: .pill,
                                toolTip: reason)
        }
    }

    /// Whether a failure is the network rather than the repository: the
    /// remote could not be reached, so the honest state is "saved here".
    static func isOffline(_ reason: String) -> Bool {
        let lowered = reason.lowercased()
        return [
            "could not resolve host", "network is unreachable", "unable to access",
            "operation timed out", "connection timed out", "connection refused",
            "could not read from remote repository", "working locally offline",
            "no route to host", "the internet connection appears to be offline",
        ].contains { lowered.contains($0) }
    }
}

// MARK: - Each store's status, in shared terms

extension NotebookGitSync.Status {
    var chipInput: SyncChipInput {
        switch self {
        case .synced: return .synced
        case .localChanges, .syncing: return .pending
        case .failed(let reason): return .failed(reason)
        }
    }
}

extension StickyBoardGitSync.Status {
    var chipInput: SyncChipInput {
        switch self {
        case .synced: return .synced
        case .localChanges, .syncing: return .pending
        case .failed(let reason): return .failed(reason)
        }
    }
}

extension ReadingListGitSync.Status {
    var chipInput: SyncChipInput {
        switch self {
        case .synced: return .synced
        case .localChanges, .syncing: return .pending
        case .failed(let reason): return .failed(reason)
        }
    }
}

extension CodePreviewGitSync.Status {
    var chipInput: SyncChipInput {
        switch self {
        case .synced: return .synced
        case .localChanges, .syncing: return .pending
        case .failed(let reason): return .failed(reason)
        }
    }
}

extension CredentialVaultGitSync.Status {
    var chipInput: SyncChipInput {
        switch self {
        case .synced: return .synced
        case .localChanges, .syncing: return .pending
        case .failed(let reason): return .failed(reason)
        }
    }
}

extension ShiftGitSync.Status {
    var chipInput: SyncChipInput {
        switch self {
        case .synced: return .synced
        case .localChanges, .syncing: return .pending
        case .failed(let reason): return .failed(reason)
        case .conflict(let fileCount):
            return .needsChoice(CountWords.counted(fileCount, "file") + (fileCount == 1 ? " needs" : " need")
                                + " a decision. Click to resolve.")
        }
    }
}

extension WhiteboardGitSync.Status {
    var chipInput: SyncChipInput {
        switch self {
        case .checking: return .checking
        case .off: return .notSetUp
        case .localChanges, .syncing, .waitingToMerge: return .pending
        case .synced(let skipped) where skipped.isEmpty: return .synced
        case .synced(let skipped):
            let names = skipped.map { "\u{201C}\($0.name)\u{201D}: \($0.reason)." }
            return .failed(([CountWords.counted(skipped.count, "board") + " not synced."] + names)
                .joined(separator: "\n"))
        case .offline(let reason): return .offline(reason)
        case .failed(let reason): return .failed(reason)
        }
    }
}

// MARK: - The page's side

/// A page that keeps the captain's things in a synced store. The shell draws
/// its state as the one `SyncStatusChip` on the page's header line, and
/// re-reads it whenever the page says its subtitle may have changed.
@MainActor
protocol WorkspaceSyncStatusProviding: AnyObject {
    var workspaceSyncInput: SyncChipInput { get }
    /// A click the page answers itself. `false` opens the sync panel.
    func workspaceSyncChipClicked() -> Bool
}

extension WorkspaceSyncStatusProviding {
    func workspaceSyncChipClicked() -> Bool { false }

    /// What the chip shows for this page now. Every reader goes through this
    /// one, so the header chip, a page's own status line and its inspector
    /// cannot disagree.
    var workspaceSyncLook: SyncChipLook? {
        SyncChipLook.of(workspaceSyncInput.confirmed(by: SyncActivity.shared.current))
    }
}

// MARK: - The chip

/// The page's sync state as a dot and a word, or a capsule. A button: it
/// takes a click, the keyboard press and VoiceOver's press, and says its
/// state to VoiceOver.
final class SyncStatusChip: HoverHighlightView {
    private let dotWord = HelmStatusPill(style: .dotWord)
    private let capsule = HelmStatusPill(style: .pill)
    private(set) var look: SyncChipLook?
    var onClick: (() -> Void)?
    // `nonisolated(unsafe)` because `deinit` is nonisolated and removes this
    // observation. Written on main only, and read once more in `deinit`.
    nonisolated(unsafe) private var themeToken: ThemeObservation?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        mount(dotWord)
        // Gotcha (5): the chip keeps its width; the subtitle gives way.
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(clicked)))
        pressScale = 0.97
        isHidden = true
        themeToken = ThemeManager.shared.observe { [weak self] _ in self?.apply() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        if let themeToken { ThemeManager.shared.unobserve(themeToken) }
    }

    func configure(_ look: SyncChipLook?) {
        self.look = look
        apply()
    }

    private func apply() {
        guard let look else {
            isHidden = true
            return
        }
        isHidden = false
        let pill = look.style == .dotWord ? dotWord : capsule
        mount(pill)
        pill.configure(text: look.text, tint: look.tint, theme: ThemeManager.shared.theme)
        toolTip = look.toolTip
        accessibilityLabelOverride = "Sync: \(look.text)"
        setAccessibilityHelp("Shows where this page is saved and how its sync stands")
    }

    /// Only the pill on show is in the chip. A hidden view still takes part
    /// in layout (gotcha (15)), so with both pinned to the chip's edges a
    /// "Sync problem" capsule kept the chip its width after the state went
    /// back to "Synced", and the dot and word sat at the start of a wide,
    /// empty chip.
    private func mount(_ pill: HelmStatusPill) {
        guard pill.superview !== self else { return }
        for other in [dotWord, capsule] where other !== pill { other.removeFromSuperview() }
        pill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pill)
        NSLayoutConstraint.activate([
            pill.leadingAnchor.constraint(equalTo: leadingAnchor),
            pill.trailingAnchor.constraint(equalTo: trailingAnchor),
            pill.topAnchor.constraint(equalTo: topAnchor),
            pill.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @objc private func clicked() { onClick?() }

    #if FM_SELFTESTS
    var debugText: String { look.map { ($0.style == .dotWord ? dotWord : capsule).label.stringValue } ?? "" }
    #endif
}
