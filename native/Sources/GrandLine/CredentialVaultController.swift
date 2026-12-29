// Grand Line - native macOS app.
//
// **Poneglyph** - the captain's personal credential vault. Its own standalone
// destination (`DestinationSlotID.poneglyph`), reachable from its Stores card
// - not a Setup sub-page any more, see below.
//
// **History, so the naming doesn't read as arbitrary.** This page originally
// took over Automic Vault's `.vault` destination and was labeled "Vault"
// itself (`fm/implement-grand-line-secrets-vault-poneg-ad`) - Automic Vault's
// own hardening panel moved under Setup at the same time, renamed
// **Poneglyph**, his own naming call: *"Since we are using lot of the ship and
// one piece theme, I would suggest the name of the application or the feature
// instead of tool hardening as 'Poneglyph.'"* After seeing the two live, the
// captain judged that backwards - Automic Vault is the vault he already relies
// on daily, so `fm/swap-vault-poneglyph-naming-in-grand-lin-1f` gave it back
// the `.vault` destination and the "Vault" label (see `VaultController.swift`'s
// header), and this page took the "Poneglyph" name in its place, moving under
// Setup as its fifth tab (`SetupContainerController`/`SetupTab.poneglyph`, at
// the time). It shared that container's one slot with
// Updates/Bootstrap/Automation/GitHub Sync for a while - which meant opening
// it from its Stores card showed a page titled "Setup" with all four of those
// pages' tab strip above it, reading as though the credential vault were part
// of Engineering's setup pipeline rather than the fully separate feature it
// is. `fm/poneglyph-own-destination-and-strawhat-toolbar-shortcut` gave it its
// own destination slot instead (see `DestinationRegistry.swift`), the same
// standalone shape `.strawHat` already has - `SetupTab.poneglyph` no longer
// exists. Nor does the container: `fm/grandline-separate-setup-destinations`
// made the identical move for the four pages left behind, so
// `SetupContainerController` and `SetupTab` are both gone and every one of
// those five destinations now shows its own title. Automic Vault's actual job (gating what a CLI tool may do with a
// credential) is genuinely useful and unchanged throughout; what it is not, by
// its own written architecture decision, is a retrieval-based password
// manager, which is what this page is. Two very different things that have
// spent this app's history trading names, never behaviour.
//
// **The page has exactly two states**, and which one shows is decided by what
// is on disk rather than by a flag: the unlock/setup gate
// (`CredentialVaultUnlockView`) or the credential table. There is no third
// "empty" state - an unlocked vault with no credentials shows the table's own
// empty row, so "add your first credential" sits where every later credential
// will.
//
// **The master password is independent from the app lock**, by the captain's
// second decision: *"Let us have different passwords for the vault as well as
// the application password."* Two keys, neither derived from the other. The
// app's own lock (`LockScreenController`) still gates the whole window; this
// gates this page.
//
// **Auto-lock.** One `Timer`, one idle check, driven by `VaultSettings`. It
// re-locks on idle, on the app locking, and on quit - and deliberately does NOT
// re-lock merely because the captain navigated to another destination: a vault
// that closed itself every time he looked at Console would be unusable, and the
// whole-app lock already covers walking away.

import AppKit
import LocalAuthentication

final class CredentialVaultController: NSViewController, DaylightDrillActions, HelmSplitPageHosting {

    // MARK: State

    let store: CredentialVaultStore
    private let unlockView = CredentialVaultUnlockView()
    private let searchField = HelmSearchField(placeholder: "Search titles, accounts and tags")
    /// P9: the page's split view, which holds the hero column (`heroColumn`)
    /// as a real sidebar.
    private(set) var splitPage: HelmSplitPage?
    private let inspector = CredentialVaultInspectorView()
    /// UI-32: the kit's status pill.
    private let clipboardPill = HelmStatusPill()
    private let addButton = HelmButton(title: "Add credential", variant: .primary, symbol: "plus")
    private let lockButton = HelmButton(title: "Lock", variant: .secondary, symbol: "lock.fill")
    private let settingsButton = HelmButton(title: "", variant: .quiet, symbol: "gearshape")
    /// F17. Its own header action rather than a row inside Settings: the
    /// recovery key is the answer to "what if I forget the master password",
    /// and a captain who is worried about that is not going to find it three
    /// clicks inside a preferences sheet. Same reasoning the mockup's own
    /// note gives for pairing it with import.
    private let recoveryButton = HelmButton(title: "", variant: .quiet, symbol: "shield.lefthalf.filled")

    private var tableContainer: NSView!
    /// The search row over the table, kept so the clipboard countdown can
    /// show and hide its pill in it.
    private var filterRowView: HelmFilterBar?

    // MARK: The presentation (`buildSidebarPresentation`, at the end of this file)

    private lazy var credentialTable = HelmDataTable(columns: [
        .init(id: "name", title: "Name", width: 240, minWidth: 200, flexible: true),
        .init(id: "kind", title: "Kind", width: 100, hiddenBelow: 900),
        .init(id: "tags", title: "Tags", width: 150, hiddenBelow: 820),
        // FA-UX-10: the actions column grew by "Copy password" on the hovered
        // row, so these two give back what their content never used: the
        // 2FA cell is measured whole in the vault view suite, and Last used
        // is as wide as its words. 2FA is optional at 0, so it steps out
        // last and only when the row's actions would otherwise run past the
        // card - which every row's Reveal, Copy and ⋯ did at 1280pt with the
        // inspector open, before this.
        .init(id: "twofa", title: "2FA", width: Self.twoFactorColumnWidth, hiddenBelow: 0),
        .init(id: "used", title: "Last used", width: 110, hiddenBelow: 700, fitsContent: true),
    ], actionsWidth: Self.actionsColumnWidth, compactActionsWidth: Self.compactActionsColumnWidth,
       reorderType: CredentialVaultDragPasteboard.credentialType)
    /// The live 2FA cells on the table, by credential id, which the ticker
    /// updates in place rather than reloading the table every second.
    private var totpCells: [String: CredentialTOTPCell] = [:]
    /// S-3 on the page-redesign board: the Kinds and Collections column is a
    /// `HelmHeroColumn` in the split's sidebar pane, with the vault's state
    /// and the auto-lock ring at its top, the rows in the hero's ink and Lock
    /// now at its foot. Built once by `adoptHeroColumn`.
    private(set) var heroColumn: HelmHeroColumn?
    /// The column's rows, by `CredentialVaultSidebar.rowID(for:)`.
    private var heroRows: [String: HelmHeroNavRow] = [:]
    private lazy var heroLockButton = HelmButton(title: "Lock now", variant: .secondary, size: .small,
                                                 symbol: "lock.fill", target: self, action: #selector(lockTapped))
    var onInspectorContentChanged: (() -> Void)?
    var onShowInspector: (() -> Void)?
    /// The credential the inspector is showing, if any. Survives a re-render
    /// (a store change, a theme change, a search) so the panel does not empty
    /// itself under the captain while they are reading it.
    var selectedID: String?
    private var themeObservation: ThemeObservation?

    private var query = ""
    /// Which sidebar collection is showing. F16 widened this from a
    /// `CredentialCategory?` to `CredentialVaultSidebar.Selection`, which
    /// carries the kind axis as well - see that type.
    private var collectionFilter: CredentialVaultSidebar.Selection = .all
    /// Which rows currently have their value on screen. Keyed by credential id
    /// so the state survives a `reloadData` - which happens on every store
    /// change, including one caused by a *different* row's copy.
    private var revealedIDs: Set<String> = []

    private var autoLockTimer: Timer?
    /// F16's 1Hz subscription, held so it can be dropped when the page goes
    /// off screen.
    private var totpObservation: UUID?
    private var lastInteraction = Date()

    /// The credential this page most recently opened a detail sheet for, so a
    /// store change can refresh it. Kept weak-by-id rather than by reference:
    /// the record is a value type and the store's copy is the truth.

    override init(nibName: String?, bundle: Bundle?) {
        // GL-23, and F21's reason for moving it: the vault store lives on
        // `GrandLineServices` rather than here, so the Copy Credential App
        // Intent reaches the *unlocked* store this page is showing rather than
        // a second, permanently-locked instance of its own. This destination
        // mounts lazily (GL-37), so the store also has to outlive any one
        // mounting of it - which a property on this controller could not do.
        self.store = GrandLineServices.shared.vault
        super.init(nibName: nibName, bundle: bundle)
    }

    convenience init() { self.init(nibName: nil, bundle: nil) }

    /// An injected store, for self-tests - never reaches the production git
    /// sync when handed a scratch root.
    init(store: CredentialVaultStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        autoLockTimer?.invalidate()
        if let themeObservation { ThemeManager.shared.unobserve(themeObservation) }
    }

    // MARK: Drill header (Daylight §6.4)

    var onDrillSubtitleChanged: (() -> Void)?

    var drillHeaderSubtitle: String? {
        guard store.isUnlocked else {
            switch store.loadState() {
            case .absent: return "Not set up yet"
            case .unreadable: return "Unavailable"
            case .present: return "Locked"
            }
        }
        let total = store.credentials.count
        let shown = filteredCredentials().count
        let base = total == 1 ? "1 credential" : "\(total) credentials"
        let scoped = shown == total ? base : "\(shown) of \(base)"
        // The sync state matters here - it is the portability promise - and
        // it is the header's sync chip now (FA-UX-03), in the words every
        // page uses.
        return scoped
    }

    /// Add is the page's own action and belongs in the header cluster; Lock and
    /// Settings sit beside it because both are page-level and neither has a
    /// home in the table below. All three are hidden while locked - there is
    /// nothing to add to, lock, or configure behind the gate.
    var drillHeaderActions: [NSView] { [recoveryButton, settingsButton, lockButton, addButton] }

    // MARK: Layout

    override func loadView() {
        // A plain, layer-backed, theme-filled root - never an
        // `NSVisualEffectView` for a full-size destination (AGENTS.md gotcha
        // #8).
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 1136, height: 660))
        root.wantsLayer = true
        view = root
        // FA-UX-03: the header's sync chip follows the vault's backup.
        store.gitSync?.observeStatus { [weak self] _ in self?.onDrillSubtitleChanged?() }

        buildTableContainer()
        unlockView.onCreate = { [weak self] password in self?.createVault(password) }
        unlockView.onUnlock = { [weak self] password in self?.attemptUnlock(password) }
        unlockView.onUnlockWithTouchID = { [weak self] in self?.attemptTouchIDUnlock() }
        unlockView.onUnlockWithRecoveryKey = { [weak self] code in self?.attemptRecoveryUnlock(code) }

        for child in [unlockView, tableContainer!] as [NSView] {
            child.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(child)
            NSLayoutConstraint.activate([
                child.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                child.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                child.topAnchor.constraint(equalTo: root.topAnchor),
                child.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            ])
        }

        addButton.target = self
        addButton.action = #selector(addTapped)
        lockButton.target = self
        lockButton.action = #selector(lockTapped)
        settingsButton.target = self
        settingsButton.action = #selector(settingsTapped)
        settingsButton.toolTip = "Poneglyph settings and audit log"
        recoveryButton.target = self
        recoveryButton.action = #selector(recoveryTapped)
        recoveryButton.toolTip = "Recovery key and CSV import"

        store.observe { [weak self] in self?.render() }
        CredentialVaultClipboard.shared.onCountdown = { [weak self] remaining in
            self?.renderClipboardCountdown(remaining)
        }

        // Registered last, and `refreshTheme`-style re-applied at the end -
        // `ThemeManager.observe` fires synchronously at registration, which for
        // a page whose subviews are built above is fine, but the second call is
        // what covers anything built after it (this codebase's most-repeated
        // bug class - see `HelmFormSheet`'s own note).
        themeObservation = ThemeManager.shared.observe { [weak self] theme in self?.applyTheme(theme) }
        applyTheme(ThemeManager.shared.theme)
        registerWithAppLockGate()
        render()

        // P-03 of the 2026-11-25 review: the sidebar is the only layout, so
        // the page builds its sidebar presentation as part of loading.
        buildSidebarPresentation()
    }

    /// The page is two columns: the hero column in the split's sidebar pane
    /// (`adoptHeroColumn`), and the search row over the credential table. The
    /// credential inspector is the shell's own pane, not a column of this page
    /// (`buildSidebarPresentation`).
    ///
    /// **Window-floor discipline** (gotchas (13)/(14)): the table is the
    /// flexible column and carries only a 499-priority minimum, below
    /// `NSLayoutPriorityWindowSizeStayPut`, so this page can never stop the
    /// window shrinking. `AppShellBodyWidthSelfTest` sweeps every destination
    /// for exactly that.
    private func buildTableContainer() {
        let container = NSView()
        tableContainer = container

        searchField.onTextChanged = { [weak self] text in
            guard let self else { return }
            self.query = text
            self.noteInteraction()
            self.render()
        }
        searchField.translatesAutoresizingMaskIntoConstraints = false

        // The clipboard countdown. Hidden unless a copy is pending, which is
        // the "quiet until it matters" rule `PRODUCT.md` states - a permanent
        // "nothing copied" pill would be noise.
        let clearNowButton = HelmButton(title: "Clear now", variant: .quiet, size: .small,
                                        target: self, action: #selector(clearClipboardNow))
        clearNowButton.setContentHuggingPriority(.required, for: .horizontal)

        // S16: a `HelmFilterBar` - the search (which takes the slack) and the
        // clipboard countdown trailing.
        let filterRow = HelmFilterBar(search: searchField, trailing: [clipboardPill, clearNowButton])
        filterRow.activeFilterCount = { [weak self] in (self?.query ?? "").isEmpty ? 0 : 1 }
        clipboardPill.setContentHuggingPriority(.required, for: .horizontal)
        // The countdown pill and its Clear-now button are one unit, shown and
        // hidden together - a "Clear now" button with no countdown beside it
        // would be offering to clear a clipboard this app did not write.
        clipboardPillGroup = [clipboardPill, clearNowButton]
        clipboardPillGroup.forEach { filterRow.setPageHidden($0, true) }

        wireInspector()

        let card = credentialTable.card
        card.translatesAutoresizingMaskIntoConstraints = false
        let gutter = HelmMetrics.pageGutter

        // P9: the hero column sits in a real split-view sidebar - draggable,
        // collapsible and answering Toggle Sidebar. The search row and the
        // table are the content.
        let split = HelmSplitPage(sidebarWidth: gutter + HelmPageSidebar.width,
                                  minimum: HelmPageSidebar.width * 0.8,
                                  maximum: HelmPageSidebar.width * 1.6,
                                  surface: .pageGround)
        addChild(split)
        container.addSubview(split.view)
        let pane = split.contentPane
        for child in [filterRow, card] as [NSView] {
            pane.addSubview(child)
        }
        splitPage = split
        let tableMinimum = card.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.tableMinimumWidth)
        tableMinimum.priority = HelmDaylightPriority.contentTie
        filterRowView = filterRow

        NSLayoutConstraint.activate([
            split.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            split.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            split.view.topAnchor.constraint(equalTo: container.topAnchor),
            split.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            // The search row sits over the table only, not over the hero
            // column - searching scopes the table, and a field spanning the
            // column would imply it searched that too.
            filterRow.leadingAnchor.constraint(equalTo: pane.leadingAnchor,
                                               constant: HelmMetrics.s5 - HelmSplitPage.dividerThickness),
            filterRow.trailingAnchor.constraint(equalTo: pane.trailingAnchor, constant: -gutter),
            // S03: the page frame's first-content line.
            HelmPageScaffold.pinFirstContent(filterRow, in: pane),

            card.leadingAnchor.constraint(equalTo: filterRow.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: filterRow.trailingAnchor),
            card.topAnchor.constraint(equalTo: filterRow.bottomAnchor, constant: HelmMetrics.s3),
            card.bottomAnchor.constraint(equalTo: pane.bottomAnchor, constant: -gutter),
            tableMinimum,
        ])
    }

    /// The narrowest the credential table is allowed to get before the window
    /// itself has to give. Held *below* `NSLayoutPriorityWindowSizeStayPut` so
    /// it can never become a window-width floor.
    static let tableMinimumWidth: CGFloat = 300

    /// Every callback the inspector needs. The gate, the audit event and the
    /// clipboard all stay on the page - the panel only ever asks.
    private func wireInspector() {
        inspector.onEdit = { [weak self] credential in self?.presentEditor(editing: credential) }
        inspector.onDelete = { [weak self] credential in self?.confirmDelete(id: credential.id) }
        inspector.onCopy = { [weak self] credential in self?.copyValue(id: credential.id) }
        inspector.onCopyAccount = { [weak self] credential in self?.copyAccount(id: credential.id) }
        inspector.onReveal = { [weak self] credential, completion in
            guard let self else { return completion(false) }
            // Defence in depth, kept verbatim from the sheet this panel
            // replaces: the panel holds its own copy of the credential, so one
            // that somehow outlives a lock must still refuse to put the value
            // on screen. `clearInspector()` is the other half; neither alone is
            // enough (see `CredentialVaultInspector.swift`'s header).
            guard self.store.isUnlocked else { return completion(false) }
            self.noteInteraction()
            self.gateForReveal(credential) { allowed in
                if allowed { self.store.recordReveal(id: credential.id) }
                completion(allowed)
            }
        }
    }

    private var clipboardPillGroup: [NSView] = []

    static let allTabID = CredentialVaultSidebar.allRowID

    // MARK: Appearance

    override func viewDidLayout() {
        super.viewDidLayout()
        fitHeroColumnWidth()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        noteInteraction()
        startAutoLockTimer()
        render()
        startTOTPTicker()
        if !store.isUnlocked { unlockView.focusPasswordField() }
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        // GL-13/§3.2: a timer that only matters while this page is the thing on
        // screen must not keep waking the process from a hidden destination.
        // The vault stays unlocked - see this file's header on why navigating
        // away is not a lock trigger - so re-locking on idle resumes the next
        // time the page is looked at.
        autoLockTimer?.invalidate()
        autoLockTimer = nil
        // GL-13, same reasoning: nobody can see a countdown on a hidden
        // page, and the ticker stops itself once its last observer leaves.
        stopTOTPTicker()
    }

    // MARK: F16 - the live 2FA countdown

    /// One subscription for the whole table, not one per row. Each tick
    /// updates the live 2FA cells in place (`tickTableTOTP`) rather than
    /// reloading the table, which would drop the selection and the scroll
    /// position once a second.
    private func startTOTPTicker() {
        guard totpObservation == nil else { return }
        totpObservation = TOTPTicker.shared.observe { [weak self] in
            guard let self, self.store.isUnlocked else { return }
            self.tickTableTOTP()
            self.heroColumn?.setRing(self.heroAutoLockRing())
        }
    }

    private func stopTOTPTicker() {
        TOTPTicker.shared.unobserve(totpObservation)
        totpObservation = nil
    }

    // MARK: Render

    private func render() {
        let unlocked = store.isUnlocked
        tableContainer.isHidden = !unlocked
        unlockView.isHidden = unlocked
        for action in drillHeaderActions { action.isHidden = !unlocked }

        if unlocked {
            renderHeroColumn()
            renderTable()
            renderInspector()
        } else {
            // Nothing selected survives the gate - the panel holds a decrypted
            // credential, so a locked page must not be one back-navigation away
            // from showing it again.
            clearInspector()
            switch store.loadState() {
            case .absent:
                unlockView.setMode(.create)
            case .present:
                unlockView.setMode(.unlock(touchIDAvailable: store.settings.touchIDUnlockEnabled
                                           || CredentialVaultKeyStore.hasStoredKey,
                                           recoveryAvailable: store.recoveryKeyExistsOnDisk))
            case .unreadable(let reason, let backupPath):
                unlockView.setMode(.unreadable(reason: reason, backupPath: backupPath))
            }
        }
        onDrillSubtitleChanged?()
        onInspectorContentChanged?()
    }

    /// Show whatever is selected, or the panel's own empty state.
    ///
    /// A credential that has been deleted, or filtered out of the table by
    /// a search the captain has since typed, drops the selection rather than
    /// leaving the panel showing a record they can no longer see beside it.
    private func renderInspector() {
        guard let selectedID,
              let credential = store.credential(id: selectedID),
              filteredCredentials().contains(where: { $0.id == selectedID }) else {
            self.selectedID = nil
            inspector.clear()
            return
        }
        inspector.show(credential, auditEvents: store.auditLog.filter { $0.itemID == selectedID })
    }

    func filteredCredentials() -> [VaultCredential] {
        store.credentials.filter { credential in
            collectionFilter.includes(credential) && credential.matches(query)
        }
    }

    /// What one credential's row says and does. `renderTable()` draws it; see
    /// `CredentialRowModel.swift` for why the revealed value replaces the
    /// account line rather than taking a third one.
    func row(for credential: VaultCredential) -> CredentialRowModel {
        let revealed = revealedIDs.contains(credential.id)
        let meta: String
        let metaIsCode: Bool
        if credential.kind == .secureNote {
            // GL-14's instinct on a row: say what is there without showing
            // it. A line count is a fact about the note; its first line
            // would be its contents.
            let lines = credential.secret.isEmpty
                ? 0
                : credential.secret.split(separator: "\n", omittingEmptySubsequences: false).count
            meta = lines == 0
                ? "An empty note \u{00B7} encrypted with the vault key"
                : "\(lines) line\(lines == 1 ? "" : "s") \u{00B7} encrypted with the vault key"
            metaIsCode = false
        } else if revealed {
            meta = credential.secret.isEmpty ? "(no value stored)" : credential.secret
            metaIsCode = true
        } else {
            meta = Self.metaLine(for: credential)
            metaIsCode = false
        }
        let id = credential.id
        // F16: a secure note is prose, not a value to paste. It offers
        // neither Reveal (six lines will not fit on a row's meta line) nor
        // Copy (a break-glass procedure on the pasteboard is how it ends up
        // in a chat window) - it opens in the inspector, which is what the
        // mockup's own row shows.
        let isNote = credential.kind == .secureNote
        var row = CredentialRowModel(
            title: credential.title, meta: meta, metaIsCode: metaIsCode,
            symbol: isNote ? credential.kind.symbol : credential.category.symbol,
            isRevealed: revealed, requiresTouchID: credential.requiresTouchIDToReveal)
        row.reveal = isNote ? nil : { [weak self] in self?.toggleReveal(id: id) }
        row.copy = isNote ? nil : { [weak self] in self?.copyValue(id: id) }
        let hasAccount = !isNote && !credential.account.isEmpty
        row.secretNoun = credential.category.secretNoun
        row.overflow = [
            .init(title: "Show in Inspector", symbol: "info.circle") { [weak self] in
                // The inspector is the shell's pane, so this also opens it
                // if the captain had closed it.
                self?.selectCredential(id: id)
                self?.onShowInspector?()
            },
            .init(title: "Edit\u{2026}", symbol: "pencil") { [weak self] in self?.openEditor(id: id) },
        ]
        // FA-UX-10: both copies by name - the value's for a keyboard or
        // VoiceOver user who never hovers the row, and the user name's, which
        // has no button of its own on the row.
        if !isNote {
            row.overflow.append(.init(title: "Copy \(credential.category.secretNoun)", symbol: "doc.on.doc") {
                [weak self] in self?.copyValue(id: id)
            })
        }
        if hasAccount {
            row.overflow.append(.init(title: "Copy user name", symbol: "person.crop.circle") { [weak self] in
                self?.copyAccount(id: id)
            })
        }
        row.overflow.append(.init(title: "Delete\u{2026}", symbol: "trash") { [weak self] in self?.confirmDelete(id: id) })
        return row
    }

    private static func metaLine(for credential: VaultCredential) -> String {
        var parts: [String] = []
        if !credential.account.isEmpty { parts.append(credential.account) }
        if let used = credential.lastUsedAt {
            parts.append("used \(CredentialVaultFormat.relative(used))")
        } else {
            parts.append("never used")
        }
        return parts.joined(separator: " \u{00B7} ")
    }

    private func renderClipboardCountdown(_ remaining: Int?) {
        guard let remaining else {
            clipboardPillGroup.forEach { filterRowView?.setPageHidden($0, true) }
            return
        }
        clipboardPillGroup.forEach { filterRowView?.setPageHidden($0, false) }
        clipboardPill.configure(text: "Clipboard clears in \(remaining)s", tint: .warn)
    }

    // MARK: Unlock / lock

    private func createVault(_ password: String) {
        // R4-UX-02: read when Create is pressed. The page re-renders the
        // create state while the vault is written, which puts the toggle
        // back to its default before the completion runs.
        let wantsRecoveryKit = unlockView.wantsRecoveryKitAfterCreate
        unlockView.setBusy(true)
        // The store derives off the main thread (PBKDF2 at 600k rounds is
        // hundreds of milliseconds) and makes every mutation, the write and
        // `onChange` back on main (REL-20). This controller used to run the
        // whole store call on a background queue, which rebuilt this page
        // off the main thread through `store.onChange`.
        store.createVault(masterPassword: password) { [weak self] result in
            guard let self else { return }
            self.unlockView.setBusy(false)
            switch result {
            case .success:
                self.unlockView.clearPasswordFields()
                self.noteInteraction()
                self.render()
                // R4-UI-07: named as the create button named it.
                Toast.show(in: self.view, message: "Vault created")
                // R4-UX-02: the recovery step the creation copy promises.
                // The vault was created unlocked, so this is the same sheet
                // and the same gate as the toolbar's button.
                if wantsRecoveryKit { self.openRecoveryKit() }
            case .failure(let error):
                self.unlockView.showMessage(error.localizedDescription)
            }
        }
    }

    private func attemptUnlock(_ password: String) {
        unlockView.setBusy(true)
        store.unlock(masterPassword: password) { [weak self] outcome in
            guard let self else { return }
            self.unlockView.setBusy(false)
            self.handleUnlockOutcome(outcome)
        }
    }

    private func attemptTouchIDUnlock() {
        unlockView.setBusy(true)
        store.unlockWithTouchID { [weak self] outcome in
            guard let self else { return }
            self.unlockView.setBusy(false)
            self.handleUnlockOutcome(outcome)
        }
    }

    /// F17: the printed-key door.
    ///
    /// Shares `handleUnlockOutcome` with the other two, so an unlock is
    /// recorded, throttled and rendered identically however it happened -
    /// and then adds the one thing this door owes the captain: a prompt to
    /// choose a new master password, because they got in without knowing
    /// the old one and the vault must not be left openable only by a sheet
    /// of paper.
    private func attemptRecoveryUnlock(_ code: String) {
        unlockView.setBusy(true)
        store.unlockWithRecoveryKey(code) { [weak self] outcome in
            guard let self else { return }
            self.unlockView.setBusy(false)
            self.handleUnlockOutcome(outcome)
            guard case .unlocked = outcome else { return }
            self.promptForNewMasterPasswordAfterRecovery()
        }
    }

    /// After a recovery unlock, the old password is - by definition -
    /// unknown, and the recovery wrap the captain just used is still the
    /// only spare key. `HelmConfirm` states that, and the Settings sheet is
    /// where the change actually happens (one password-change UI, not two).
    private func promptForNewMasterPasswordAfterRecovery() {
        let change = HelmConfirm.confirm(
            title: "Set a new master password",
            body: "You unlocked this vault with a recovery key, so the old master password is still the one "
                + "on the vault and you do not know it. Choose a new one now - the recovery key you just used "
                + "stops working when you do, and Poneglyph will offer you a new one to print.",
            confirmTitle: "Change it now",
            cancelTitle: "Later",
            confirmIsDefault: true,
            symbol: "key.fill",
            hue: RailDestination.poneglyph.domainHue)
        guard change else { return }
        settingsTapped()
    }

    private func handleUnlockOutcome(_ outcome: VaultUnlockOutcome) {
        switch outcome {
        case .unlocked:
            unlockView.clearPasswordFields()
            unlockView.showMessage("")
            revealedIDs.removeAll()
            noteInteraction()
            render()
        case .wrongPassword(let remaining):
            unlockView.showMessage(remaining <= 2
                                   ? "That's not the right password. \(remaining) more \(remaining == 1 ? "try" : "tries") before a delay."
                                   : "That's not the right password.")
        case .throttled(let after):
            unlockView.showMessage("Too many attempts. Try again in \(Self.humanDelay(after)).")
        case .unreadable(let reason):
            unlockView.showMessage(reason)
            render()
        case .noVaultYet:
            render()
        case .failed(let message):
            unlockView.showMessage(message)
        case .staleTouchIDKey:
            // B17: says what actually happened and what to do about it, and
            // re-renders because the Touch ID button has to go - the store
            // removed the key that made it offerable, so leaving it on screen
            // would offer a second tap that cannot work either.
            // Full review 2026-11-25, B-03: render first. `render()` puts the
            // gate back in its unlock mode, and `setMode` clears the message,
            // so a message shown before it was gone before it was seen.
            render()
            unlockView.showMessage(Self.staleTouchIDKeyMessage)
        }
    }

    static let staleTouchIDKeyMessage =
        "The stored Touch ID key no longer matches this vault - unlock with your password."

    private static func humanDelay(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded(.up))
        if whole < 60 { return "\(whole) seconds" }
        let minutes = whole / 60
        return "\(minutes) minute\(minutes == 1 ? "" : "s")"
    }

    /// UX1's "Lock Poneglyph" ⌘K verb - the page's own Lock button action,
    /// not a second copy, so a locked vault ends up in exactly the same state
    /// whichever way it was asked.
    func lockFromMenu() { lockTapped() }

    @objc private func lockTapped() {
        store.lock(reason: "manual")
        dismissOpenSheets()
        clearInspector()
        revealedIDs.removeAll()
        render()
        unlockView.focusPasswordField()
    }

    // MARK: Auto-lock

    private func startAutoLockTimer() {
        autoLockTimer?.invalidate()
        guard store.settings.autoLockSeconds > 0 else { return }
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in self?.checkAutoLock() }
        // §3.4's rule: every repeating timer in this app sets a tolerance, so
        // its ticks can be batched rather than being hard wake-ups.
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        autoLockTimer = timer
    }

    private func checkAutoLock() {
        guard store.isUnlocked, store.settings.autoLockSeconds > 0 else { return }
        guard Date().timeIntervalSince(lastInteraction) >= TimeInterval(store.settings.autoLockSeconds) else { return }
        let minutes = store.settings.autoLockSeconds / 60
        store.lock(reason: "\(minutes) minute\(minutes == 1 ? "" : "s") idle")
        dismissOpenSheets()
        clearInspector()
        revealedIDs.removeAll()
        render()
    }

    /// Any deliberate action on this page counts as presence. Deliberately not
    /// wired to a global `NSEvent` monitor: this vault's idle clock is about
    /// *this page*, and the whole-app lock already watches for the captain
    /// walking away from the machine.
    private func noteInteraction() {
        lastInteraction = Date()
    }

    // MARK: Reveal / copy

    /// Reveal: on screen only. Never touches the clipboard - the captain's
    /// explicit split, so a screen-share never forces a value into view.
    private func toggleReveal(id: String) {
        noteInteraction()
        guard let credential = store.credential(id: id) else { return }
        if revealedIDs.contains(id) {
            revealedIDs.remove(id)
            render()
            return
        }
        gateForReveal(credential) { [weak self] allowed in
            guard let self, allowed else { return }
            self.revealedIDs.insert(id)
            self.store.recordReveal(id: id)
            self.render()
        }
    }

    /// Copy: clipboard only. Never puts the value on screen, which is the
    /// entire point of keeping the two actions separate.
    func copyValue(id: String) {
        noteInteraction()
        guard let credential = store.credential(id: id) else { return }
        guard !credential.secret.isEmpty else {
            Toast.show(in: view, message: "That credential has no value stored", kind: .warning)
            return
        }
        CredentialVaultClipboard.shared.copy(credential.secret,
                                             clearAfter: store.settings.clipboardClearSeconds)
        store.recordCopy(id: id)
        // FA-UX-10: say which field went, and when it goes again.
        Toast.show(in: view, message: Self.copiedMessage(noun: credential.category.secretNoun,
                                                         clearsAfter: store.settings.clipboardClearSeconds))
    }

    /// F16: copy the current 2FA code.
    ///
    /// Derived from `TOTPTicker.shared.now` - the same clock the row is
    /// drawing from - rather than a fresh `Date()`, so what lands on the
    /// clipboard is exactly the code the captain was looking at when they
    /// clicked. The code goes out concealed and on the same auto-clear timer
    /// as any other vault value, and it is audited as a copy: a 2FA code is
    /// a credential for the thirty seconds it lives.
    ///
    /// The clear timer is the *shorter* of the clipboard setting and the
    /// code's own remaining life, because a code that has already rotated is
    /// not a secret worth holding - and leaving it there invites pasting it
    /// after it stopped working.
    private func copyTOTPCode(id: String) {
        noteInteraction()
        guard let credential = store.credential(id: id), let config = credential.totp else { return }
        let now = TOTPTicker.shared.now
        guard let code = TOTP.code(config, at: now) else {
            Toast.show(in: view, message: "That credential's 2FA seed is not readable - edit it to fix", kind: .failure)
            return
        }
        let remaining = TOTP.secondsRemaining(config, at: now)
        CredentialVaultClipboard.shared.copy(code, clearAfter: min(store.settings.clipboardClearSeconds, remaining))
        store.recordCopy(id: id)
        Toast.show(in: view, message: "Copied the 2FA code - it changes in \(remaining)s")
    }

    /// F16's menu-bar popover asks the page for its rows rather than
    /// holding a store of its own.
    ///
    /// GL-23 is the reason: `CredentialVaultStore` caches, so there must be
    /// exactly one - two instances would hold two copies of the decrypted
    /// set and race each other's writes. The menu bar therefore follows the
    /// same forward-don't-own convention every other out-of-window surface
    /// in this app uses (`AppShellController.askCrewFromMenuBar` is the
    /// worked example).
    var quickCodeEntries: [PoneglyphQuickCode] {
        guard store.isUnlocked else { return [] }
        return store.credentials
            .filter { $0.totp != nil }
            .sorted(by: VaultCredential.displayOrder)
            .map { PoneglyphQuickCode(id: $0.id, title: $0.title, account: $0.account, totp: $0.totp!) }
    }

    var isVaultUnlocked: Bool { store.isUnlocked }

    /// Copy a code from outside the window. Same clipboard writer, same
    /// auto-clear and the same `copied` audit event as the in-window row -
    /// a code copied from the menu bar is exactly as much of a disclosure.
    @discardableResult
    func copyQuickCode(id: String) -> String? {
        guard store.isUnlocked, let credential = store.credential(id: id), let config = credential.totp else { return nil }
        let now = TOTPTicker.shared.now
        guard let code = TOTP.code(config, at: now) else { return nil }
        let remaining = TOTP.secondsRemaining(config, at: now)
        CredentialVaultClipboard.shared.copy(code, clearAfter: min(store.settings.clipboardClearSeconds, remaining))
        store.recordCopy(id: id)
        return code
    }

    /// The account is not a secret, so this needs no gate, no audit event and
    /// no clipboard timer - it is the "Copy Name"-shaped convenience the old
    /// panel had, kept because it is genuinely useful when filling a login form.
    ///
    /// It does still go out **concealed** (M2), even though it is not the
    /// secret half. An account is one half of a credential, and there is no
    /// upside to letting Universal Clipboard put the captain's production
    /// usernames on other devices or to letting a clipboard-history manager
    /// archive them. Routing it through `CredentialVaultClipboard`'s shared
    /// writer rather than touching `NSPasteboard` here is the point: one
    /// function being the only way this app puts credential material on a
    /// pasteboard is what stops the *next* copy path shipping unmarked, which
    /// is exactly how this one did.
    func copyAccount(id: String) {
        noteInteraction()
        guard let credential = store.credential(id: id), !credential.account.isEmpty else {
            Toast.show(in: view, message: "No account recorded for that credential", kind: .warning)
            return
        }
        CredentialVaultClipboard.writeConcealed(credential.account, to: NSPasteboard.general)
        Toast.show(in: view, message: Self.copiedMessage(noun: "user name", clearsAfter: 0))
    }

    /// The per-item Touch ID gate. Runs the challenge off the main thread (it
    /// blocks), and reports back on it.
    private func gateForReveal(_ credential: VaultCredential, completion: @escaping (Bool) -> Void) {
        guard credential.requiresTouchIDToReveal else {
            completion(true)
            return
        }
        // R2-SEC-08: on a Mac with no biometry this used to reveal with no
        // gate at all. It asks for the login password instead
        // (`RevealAuthentication`), and refuses only on a Mac that cannot
        // authenticate its owner in any way.
        guard let policy = RevealAuthentication.livePolicy else {
            Toast.show(in: view, message: "This Mac cannot confirm it is you, so the item stays hidden", kind: .warning)
            completion(false)
            return
        }
        let context = LAContextFactory.make(reason: "Reveal \u{201C}\(credential.title)\u{201D}")
        DispatchQueue.global(qos: .userInitiated).async {
            let allowed = LAContextFactory.evaluate(context, policy: policy)
            DispatchQueue.main.async { completion(allowed) }
        }
    }

    @objc private func clearClipboardNow() {
        CredentialVaultClipboard.shared.clearNow()
    }

    // MARK: Sheets

    /// UX4: the File menu's contextual ⌘N on this page, and `⌘K`'s "New
    /// Credential" verb - the page's own "+ Add" action, not a second copy.
    ///
    /// The vault's own lock state still governs what happens next: `addTapped`
    /// is what a click on that button runs, so a locked vault refuses this
    /// exactly as it refuses the button.
    func newCredentialFromMenu() { addTapped() }

    @objc private func addTapped() {
        noteInteraction()
        presentEditor(editing: nil)
    }

    private func openEditor(id: String) {
        noteInteraction()
        guard let credential = store.credential(id: id) else { return }
        presentEditor(editing: credential)
    }

    /// F2: ⌥Space's ⌘4 landed here with a secret.
    ///
    /// Opens the ordinary Add sheet with only the secret field filled - see
    /// `CredentialVaultEditorController.capturedSecret` for why this is not a
    /// draft `VaultCredential` passed as `editing`, and
    /// `AppShellController.makeCaptureFiler` for why ⌘4 hands off at all
    /// rather than writing (the vault can be locked, and a captured line has
    /// no title).
    ///
    /// The lock is *not* checked here: the sheet is a form, not a disclosure,
    /// and `store.add` refuses on its own while locked with the error this
    /// page already reports. Opening it locked is what shows the captain the
    /// unlock screen behind it, which is the useful outcome.
    func presentCapturedCredential(secret: String) {
        noteInteraction()
        presentEditor(editing: nil, capturedSecret: secret)
    }

    private func presentEditor(editing credential: VaultCredential?, capturedSecret: String? = nil) {
        let editor = CredentialVaultEditorController(editing: credential,
                                                     capturedSecret: capturedSecret)
        editor.onSave = { [weak self] saved in
            guard let self else { return }
            let result = credential == nil ? self.store.add(saved) : self.store.update(saved)
            switch result {
            case .success:
                Toast.show(in: self.view, message: credential == nil ? "Credential added" : "Credential saved")
            case .failure(let error):
                self.reportVaultError(error)
            }
        }
        editor.onDelete = { [weak self] toDelete in
            self?.confirmDelete(id: toDelete.id)
        }
        // F16: a generated password is a secret from the moment it exists,
        // so copying one out of the sheet goes through the vault's own
        // concealed writer and its auto-clear - never a bare
        // `NSPasteboard.setString` inside the sheet.
        editor.onCopyGenerated = { [weak self] value in
            guard let self else { return }
            CredentialVaultClipboard.shared.copy(value, clearAfter: self.store.settings.clipboardClearSeconds)
            Toast.show(in: self.view,
                       message: "Copied the generated password - clears in \(self.store.settings.clipboardClearSeconds)s")
        }
        presentAsSheet(editor)
    }

    /// Select a credential: the inspector shows it, and the table row it came
    /// from reads as selected. This replaced `openDetail(id:)`, which presented
    /// a sheet - see `CredentialVaultInspector.swift`'s header for why the
    /// detail stopped being a modal.
    private func selectCredential(id: String) {
        noteInteraction()
        guard store.credential(id: id) != nil else { return }
        selectedID = id
        render()
    }

    /// A drag within the table moved a credential to a new position inside its
    /// own category. `beforeID` is the *visible* neighbor it should now sit
    /// directly above, or nil to move it to the end. The table reports a
    /// neighbor rather than an absolute index (`HelmDataTable.onReorder`)
    /// because a neighbor lets this method splice the move into the
    /// credential's real, complete category list (`store.credentials`, not the
    /// possibly search-filtered `matching` this page renders), so a captain
    /// reordering while a search is active can never scramble a hidden
    /// credential's position.
    private func reorderCredential(id draggedID: String, before beforeID: String?) {
        noteInteraction()
        guard let dragged = store.credential(id: draggedID) else { return }
        var ordered = store.credentials
            .filter { $0.category == dragged.category }
            .sorted(by: VaultCredential.displayOrder)
            .map(\.id)
        ordered.removeAll { $0 == draggedID }
        if let beforeID, let index = ordered.firstIndex(of: beforeID) {
            ordered.insert(draggedID, at: index)
        } else {
            ordered.append(draggedID)
        }
        if case .failure(let error) = store.reorderCategory(dragged.category, orderedIDs: ordered) {
            reportVaultError(error)
        }
    }

    /// F17's sheet. Reachable only while unlocked, which is what
    /// `drillHeaderActions`' own hiding already enforces - enrolling a
    /// recovery key wraps the *session's* vault key, so there is nothing to
    /// wrap behind the gate.
    @objc private func recoveryTapped() {
        noteInteraction()
        openRecoveryKit()
    }

    private func openRecoveryKit() {
        guard store.isUnlocked else { return }
        #if FM_SELFTESTS
        debugRecoveryKitOpens += 1
        #endif
        let sheet = CredentialVaultRecoverySheetController(store: store)
        sheet.onCopyCode = { [weak self] code in
            guard let self else { return }
            // Through the vault's own concealed writer and auto-clear, like
            // every other secret this app copies - and deliberately on the
            // *short* side, since a recovery key on a clipboard is the one
            // string worth losing fastest.
            CredentialVaultClipboard.shared.copy(code, clearAfter: self.store.settings.clipboardClearSeconds)
            Toast.show(in: self.view,
                       message: "Copied - paste it somewhere you trust, then print it")
        }
        sheet.onChanged = { [weak self] in self?.render() }
        presentAsSheet(sheet)
    }

    @objc private func settingsTapped() {
        noteInteraction()
        let settings = CredentialVaultSettingsController(
            settings: store.settings,
            auditEvents: store.auditLog,
            syncSummary: Self.syncSummary(store),
            touchIDAvailable: CredentialVaultKeyStore.biometryAvailable,
            unlockedViaRecoveryKey: store.unlockedViaRecoveryKey)
        settings.onSettingsChanged = { [weak self] updated in
            guard let self else { return }
            _ = self.store.updateSettings(updated)
            // A new auto-lock choice takes effect immediately rather than at
            // the next page visit.
            self.startAutoLockTimer()
        }
        settings.onSyncNow = { [weak self] in
            guard let self else { return }
            self.store.syncNow()
            Toast.show(in: self.view, message: "Backing up to your private config repo\u{2026}")
        }
        settings.onSetTouchIDUnlock = { [weak self] enabled, completion in
            guard let self else { return completion(.failure(CredentialVaultStoreError.locked)) }
            completion(enabled ? self.store.enableTouchIDUnlock() : self.store.disableTouchIDUnlock())
        }
        settings.onChangeMasterPassword = { [weak self] current, new, completion in
            guard let self else { return completion(.failure(CredentialVaultStoreError.locked)) }
            // Two PBKDF2 derivations, off the main thread - but that hop is the
            // *store's* to make, not this closure's, and the difference was a
            // real HIGH-severity defect. This used to be
            // `DispatchQueue.global { let r = store.changeMasterPassword(...) }`,
            // which put the store's own state mutation and its `onChange` -
            // i.e. `render()`, a full AppKit view rebuild - on a background
            // thread, racing the auto-lock timer's `lock()` on main over the
            // same key/file/audit-log state. `changeMasterPassword` takes a
            // completion now and owns the split itself (see its own doc
            // comment), so everything this page can observe happens on main.
            // F17: a session opened with the recovery key cannot prove the
            // old password, so it takes the store's own gated reset instead
            // - see `resetMasterPasswordAfterRecovery` for why that gate is
            // the whole security argument for it existing at all.
            if self.store.unlockedViaRecoveryKey {
                self.store.resetMasterPasswordAfterRecovery(newPassword: new, completion: completion)
            } else {
                self.store.changeMasterPassword(currentPassword: current, newPassword: new,
                                                completion: completion)
            }
        }
        presentAsSheet(settings)
    }

    private static func syncSummary(_ store: CredentialVaultStore) -> String {
        guard let sync = store.gitSync else {
            return "This vault is local to this Mac. It is not being backed up anywhere."
        }
        let location = "\(CredentialVaultGitSync.vaultSubpath)/\(CredentialVaultGitSync.vaultFileName) in your private config repo"
        switch sync.status {
        case .synced: return "Encrypted and backed up to \(location)."
        case .localChanges: return "Changes are waiting to be backed up to \(location)."
        case .syncing: return "Backing up to \(location)\u{2026}"
        case .failed(let why): return "Backup failed: \(why)"
        }
    }

    // MARK: Delete

    /// GL-30's rule: a modal for a decision that blocks something, then GL-33's
    /// undo toast for the recovery window. The report asks for both, and the
    /// mockup's own copy is used verbatim.
    private func confirmDelete(id: String) {
        guard let credential = store.credential(id: id) else { return }
        // G3: themed, with the key mapping unchanged. `confirmIsDefault:
        // false` is what keeps Return on Cancel - the same ordering
        // `CommandRiskConfirmation` uses for a destructive command, and the
        // reason this site chose it in the first place.
        guard HelmConfirm.confirm(
            title: "Delete \u{201C}\(credential.title)\u{201D}?",
            body: "The value cannot be recovered from Grand Line once this is removed. You'll have a few seconds to undo right after.",
            confirmTitle: "Delete",
            destructive: true,
            confirmIsDefault: false,
            symbol: "trash.fill",
            hue: .rose) else { return }

        switch store.delete(id: id) {
        case .success(let removed):
            revealedIDs.remove(id)
            Toast.showUndo(in: view, message: "Deleted \u{201C}\(removed.title)\u{201D}") { [weak self] in
                guard let self else { return }
                if case .failure(let error) = self.store.restore(removed) {
                    self.reportVaultError(error)
                }
            }
        case .failure(let error):
            reportVaultError(error)
        }
    }

    private func reportVaultError(_ error: Error) {
        // G3: themed, still blocking - the caller's own flow continues after
        // it and depends on the captain having read it.
        HelmConfirm.problem(title: "Couldn't update the vault",
                            body: error.localizedDescription)
    }

    // MARK: Lifecycle

    /// Read-only access for the shell's canvas closure - never for mutating.
    /// The Home canvas card asks this page for the vault's state rather than
    /// building a store of its own, which would reach the production git sync
    /// on every hub render (`DaylightModuleSelfTest.checkCanvasConstructsNoStores`).
    var credentialStore: CredentialVaultStore { store }

    /// Called by the shell on quit and when the whole app locks.
    func lockForAppLock() {
        // Deliberately *before* the `isUnlocked` guard below. A sheet can
        // outlive the vault's own lock - the auto-lock timer or the Lock button
        // can have locked the store while a detail sheet was up - so returning
        // early on an already-locked store would be exactly the case that
        // leaves a plaintext secret floating over the app's lock screen.
        dismissOpenSheets()
        // Deliberately outside the `isUnlocked` guard below, for the same
        // reason the dismissal is: the vault's own lock can already have fired
        // (auto-lock, or the Lock button) while the panel was still holding the
        // plaintext it was handed before that, so returning early on an
        // already-locked store is exactly the case worth covering.
        clearInspector()
        guard store.isUnlocked else { return }
        store.lock(reason: "app locked")
        revealedIDs.removeAll()
        render()
    }

    /// Quit-time: flush the debounced backup so a credential added seconds
    /// before quitting is still pushed.
    func shutdown(deadline: DispatchTime) {
        store.flushForTermination(deadline: deadline)
    }

    // MARK: Locking the page down
    //
    // Both of this page's remaining sheets (editor, settings) are
    // `presentAsSheet` child *windows*, layered above the app's own lock
    // overlay - the overlay is only a subview of the main window, so a sheet
    // renders on top of it. That is H2: locking cleared the key and re-rendered
    // the page behind a sheet that was still holding the decrypted credential.
    //
    // The detail used to be a third sheet, and was the worst of the three for
    // exactly that reason - it captured the plaintext at construction and
    // toggled masked/plaintext display of it with no reference to vault state.
    // It is a panel inside the page now (`CredentialVaultInspectorView`), so
    // there is no window left to dismiss; what it needs instead is emptying,
    // which is `clearInspector()` below.

    /// Dismiss every sheet this page has up. Called from all three lock paths
    /// and from the app-lock gate.
    ///
    /// `dismiss(_:)` rather than ordering the sheet's window out: a sheet is a
    /// *presentation*, and ordering its window out behind AppKit's back leaves
    /// `presentedViewControllers` believing it is still up - the same class of
    /// mistake `AppLockGate.registerLockDismissiblePopover` documents for an
    /// `NSPopover`'s own `isShown`.
    ///
    /// Iterated over a snapshot because `dismiss` mutates the array it reads.
    private func dismissOpenSheets() {
        let open = presentedViewControllers ?? []
        guard !open.isEmpty else { return }
        AppLog.keychain.info("credential vault: dismissing \(CountWords.counted(open.count, "open sheet"), privacy: .public) on lock")
        for presented in open { dismiss(presented) }
    }

    /// Drop the selection and everything the panel is holding.
    ///
    /// This is the panel's half of what `dismissOpenSheets` does for the two
    /// remaining sheets. A panel needs no dismissal - it is a subview of this
    /// page, so the app's lock overlay already covers it, which is precisely
    /// why the detail moved out of a sheet - but it *does* need emptying: the
    /// point of locking is that the decrypted value leaves memory and the
    /// screen, not that something is drawn over it.
    private func clearInspector() {
        selectedID = nil
        inspector.clear()
        // The sidebar layout's pane is the shell's: tell it there is nothing
        // to show, so it closes rather than holding an emptied panel open.
        onInspectorContentChanged?()
    }

    /// The gate registration for the sheets, and why it is `observe` rather
    /// than `registerSecondaryWindow`.
    ///
    /// Those two registrations take a window or an `NSPopover` and dismiss it
    /// *for* the caller, with `orderOut`/`performClose`. Neither is correct for
    /// a sheet: `orderOut` on a sheet's window is the stale-presentation bug
    /// above, and a sheet is not an `NSPopover`. What a sheet needs is its
    /// presenter's own `dismiss(_:)`, so this page registers the *action*
    /// instead - which is a real `AppLockGate` registration either way, and the
    /// gate is the one place that knows the app has locked.
    ///
    /// Belt as well as braces: `AppShellController.showLock` already calls
    /// `lockForAppLock()`, which dismisses. This covers any future path that
    /// sets the gate without going through that method, and costs nothing when
    /// there is no sheet up. `observe` fires synchronously at registration
    /// (with the gate's own locked-at-launch default), which dismisses the zero
    /// sheets a just-built page has.
    private func registerWithAppLockGate() {
        AppLockGate.shared.observe { [weak self] locked in
            guard locked else { return }
            self?.dismissOpenSheets()
            self?.clearInspector()
        }
    }

    // MARK: Theme

    private func applyTheme(_ theme: HelmTheme) {
        view.layer?.backgroundColor = HelmTheme.nsColor(theme.backgroundHex).cgColor
        // Every full-size destination forces its own root appearance - without
        // it, scroller chrome, menus and the shared field editor resolve
        // against the OS's light/dark rather than the Helm theme's
        // (`DestinationMountingSelfTest.everyDestinationForcesItsOwnAppearance`).
        view.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
        credentialTable.applyTheme(theme)
        inspector.applyTheme(theme)
        unlockView.applyTheme(theme)
        if !clipboardPill.isHidden {
            renderClipboardCountdown(CredentialVaultClipboard.shared.secondsRemaining)
        }
    }

    #if FM_SELFTESTS
    var debugStore: CredentialVaultStore { store }
    var debugUnlockView: CredentialVaultUnlockView { unlockView }
    var debugSearchField: HelmSearchField { searchField }
    var debugInspector: CredentialVaultInspectorView { inspector }
    var debugSelectedID: String? { selectedID }
    var debugAddButton: HelmButton { addButton }
    var debugLockButton: HelmButton { lockButton }
    var debugSettingsButton: HelmButton { settingsButton }
    var debugIsTableShowing: Bool { !tableContainer.isHidden }
    var debugIsUnlockShowing: Bool { !unlockView.isHidden }
    var debugRevealedIDs: Set<String> { revealedIDs }
    var debugClipboardPillVisible: Bool { !clipboardPill.isHidden }
    func debugRender() { render() }
    func debugSetQuery(_ text: String) { query = text; render() }
    /// Kept taking a raw *category* id, which is what every existing suite
    /// passes - F16's wider selection gets its own accessor beside it rather
    /// than churning those call sites.
    func debugSelectCategory(_ id: String) {
        collectionFilter = CredentialCategory(rawValue: id).map { .category($0) } ?? .all
        render()
    }
    func debugSelectCollection(_ selection: CredentialVaultSidebar.Selection) {
        collectionFilter = selection
        render()
    }
    func debugToggleReveal(id: String) { toggleReveal(id: id) }
    func debugCopyValue(id: String) { copyValue(id: id) }
    func debugSetLastInteraction(_ date: Date) { lastInteraction = date }
    func debugCheckAutoLock() { checkAutoLock() }
    func debugStartAutoLockTimer() { startAutoLockTimer() }
    var debugAutoLockTimerRunning: Bool { autoLockTimer?.isValid == true }
    /// How many sheets this page currently has presented - the only way a
    /// suite can assert "the lock actually dismissed the detail sheet" without
    /// reaching into AppKit's presentation bookkeeping itself.
    var debugPresentedSheetCount: Int { (presentedViewControllers ?? []).count }
    /// R4-UX-02: how many times the recovery kit was opened, counted inside
    /// the one function both routes reach - so a suite whose process cannot
    /// present a real sheet still sees the request.
    private(set) var debugRecoveryKitOpens = 0
    var debugPresentedRecoveryKit: Bool {
        (presentedViewControllers ?? []).contains { $0 is CredentialVaultRecoverySheetController }
    }
    func debugDismissSheets() { (presentedViewControllers ?? []).forEach { dismiss($0) } }
    /// The presented detail sheet, if one is up - so a suite can drive its real
    /// Reveal button and check what it does once the vault is locked.
    func debugSelectCredential(id: String) { selectCredential(id: id) }
    func debugLockTapped() { lockTapped() }
    /// Where the store's unlock completion lands, for an outcome a suite
    /// cannot produce for real (a stale Touch ID key needs the Keychain).
    func debugHandleUnlockOutcome(_ outcome: VaultUnlockOutcome) { handleUnlockOutcome(outcome) }
    var debugCredentialTable: HelmDataTable { credentialTable }
    var debugTOTPCellIDs: Set<String> { Set(totpCells.keys) }
    func debugTOTPCell(_ id: String) -> CredentialTOTPCell? { totpCells[id] }
    #endif
}

// MARK: - Touch ID challenge

/// The per-item reveal gate's `LAContext` plumbing, kept out of the controller
/// so the blocking call has one home.
///
/// Deliberately **not** `CredentialVaultKeyStore.loadKey`: that reads the stored
/// *key* and is about unlocking the vault. This is a bare presence challenge on
/// an already-unlocked vault - the report's phase-4 "per-item require Touch ID
/// to reveal" - so there is nothing to read and nothing to store.
/// R2-SEC-08: the LocalAuthentication policy behind "Require Touch ID to
/// reveal", for the vault page and the Copy Credential App Intent alike.
///
/// Touch ID when this Mac has it, and otherwise the device owner's login
/// password - never nothing. Before this, a Mac without biometry revealed the
/// item with no gate (the page) or could never copy it (the Intent). `nil`
/// only for a Mac that cannot authenticate its owner at all, where both paths
/// refuse.
enum RevealAuthentication {
    static func policy(biometryAvailable: Bool, deviceOwnerAvailable: Bool) -> LAPolicy? {
        if biometryAvailable { return .deviceOwnerAuthenticationWithBiometrics }
        if deviceOwnerAvailable { return .deviceOwnerAuthentication }
        return nil
    }

    static var livePolicy: LAPolicy? {
        policy(biometryAvailable: CredentialVaultKeyStore.biometryAvailable,
               deviceOwnerAvailable: LAContextFactory.deviceOwnerAuthAvailable)
    }
}

enum LAContextFactory {
    static func make(reason: String) -> LAContext {
        let context = LAContext()
        context.localizedReason = reason
        return context
    }

    /// Whether this Mac can authenticate its owner at all - Touch ID, Apple
    /// Watch, or the login password.
    ///
    /// **UX issue X1** needs this and the per-item reveal gate does not:
    /// the gate is offered on an already-unlocked vault, where refusing is
    /// the safe answer, whereas the app lock's fallback must not be *shown*
    /// unless it can actually be used - a dead button on the one screen
    /// nothing else is reachable from is worse than no button.
    ///
    /// `.deviceOwnerAuthentication` rather than the biometrics-only policy,
    /// deliberately: a Mac with no Touch ID still has a login password, and
    /// that is a real authentication of the device owner.
    static var deviceOwnerAuthAvailable: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    /// Blocks, so callers dispatch it off the main thread - the same
    /// `dispatchPrecondition` reasoning `KeychainKeyStore.authenticate` records
    /// (GL-25: on the main thread this freezes every window in the app).
    ///
    /// - Parameter policy: defaults to the per-item reveal gate's own choice
    ///   (biometrics when this Mac has them). X1's app-lock fallback passes
    ///   `.deviceOwnerAuthentication` explicitly, because there the login
    ///   password is a wanted second door rather than a weakening - see
    ///   `deviceOwnerAuthAvailable`.
    static func evaluate(_ context: LAContext, policy: LAPolicy? = nil) -> Bool {
        evaluateOutcome(context, policy: policy) == .confirmed
    }

    /// What one challenge ended in. Cancelled and failed are both "locked",
    /// and only `.confirmed` opens anything; they are told apart only so a
    /// cancel can read as the person's own choice rather than as an error.
    enum Outcome: Equatable {
        case confirmed
        /// The person, the system or the app dismissed the prompt.
        case cancelled
        /// Anything else: not recognised, Touch ID locked out, unavailable.
        case failed
    }

    /// `evaluate`, with the cancel told apart from a failure. Same rules:
    /// off the main thread, and no fallback to anything weaker.
    static func evaluateOutcome(_ context: LAContext, policy: LAPolicy? = nil) -> Outcome {
        dispatchPrecondition(condition: .notOnQueue(.main))
        let resolved = policy ?? (CredentialVaultKeyStore.biometryAvailable
            ? .deviceOwnerAuthenticationWithBiometrics
            : .deviceOwnerAuthentication)
        var result = Outcome.failed
        let semaphore = DispatchSemaphore(value: 0)
        context.evaluatePolicy(resolved, localizedReason: context.localizedReason) { success, error in
            result = success ? .confirmed : Self.outcome(for: error)
            semaphore.signal()
        }
        semaphore.wait()
        return result
    }

    /// A refused challenge's error, as an `Outcome`. Pure, so a suite can
    /// assert it without a prompt.
    static func outcome(for error: Error?) -> Outcome {
        guard let code = (error as? LAError)?.code else { return .failed }
        switch code {
        case .userCancel, .systemCancel, .appCancel: return .cancelled
        default: return .failed
        }
    }
}

// MARK: - The presentation

// Secrets › Secrets is the prototype's credential table, and the credential
// inspector is the shell's own pane rather than a column of this page. The
// vault's hero column holds the filters, and the search row sits over the
// table.
//
// **Nothing about the vault's gates changes.** Every row control and every
// menu item runs one method - `toggleReveal` (Touch ID where the credential
// asks for it), `copyValue`, `copyTOTPCode`, `copyAccount`, `openEditor`,
// `confirmDelete` - and the inspector is the same
// `CredentialVaultInspectorView`, so its reveal still re-checks that the vault
// is unlocked and a lock still empties it (`clearInspector`). The shell's pane
// sits under the app's lock overlay with the rest of the window.

extension CredentialVaultController: WorkspaceInspectorSource {

    func buildSidebarPresentation() {
        credentialTable.actionsAlwaysVisible = true
        credentialTable.accessibilityName = "Credentials"
        credentialTable.onSelect = { [weak self] key in
            guard let self else { return }
            if let key {
                if key != self.selectedID { self.selectCredential(id: key) }
            } else if self.selectedID != nil {
                self.selectedID = nil
                self.render()
            }
        }
        credentialTable.onReorder = { [weak self] dragged, before in
            self?.reorderCredential(id: dragged, before: before)
        }
        adoptHeroColumn()
        applyTheme(ThemeManager.shared.theme)
        render()
    }

    // MARK: S-3 - the hero column

    /// Put the hero column in the split's sidebar pane, at the board's 300pt. The pane yields to the table rather than
    /// growing the window (`HelmSplitPage` 1.2.0, the Connections column's
    /// own pin).
    private func adoptHeroColumn() {
        guard heroColumn == nil, let split = splitPage else { return }
        let column = HelmHeroColumn()
        column.setAccessibilityLabel("Secrets summary")
        heroColumn = column
        HelmSplitPage.pin(column, in: split.sidebarPane,
                          insets: NSEdgeInsets(top: HelmMetrics.pageContentInset, left: HelmMetrics.pageGutter,
                                               bottom: HelmMetrics.pageGutter, right: 0),
                          yieldsWidth: true)
        split.sidebarItem.minimumThickness = HelmSplitPage.yieldingMinimumThickness
        fitHeroColumnWidth()
        for selection in CredentialVaultSidebar.allSelections {
            let id = CredentialVaultSidebar.rowID(for: selection)
            let row = HelmHeroNavRow(id: id, symbol: Self.heroSymbol(for: selection),
                                     title: Self.heroTitle(for: selection))
            row.onSelect = { [weak self] _ in self?.heroRowSelected(selection) }
            heroRows[id] = row
        }
        heroLockButton.toolTip = "Lock the vault now"
    }

    /// The narrowest the credential table is drawn before its 2FA and row
    /// controls would run past its card: the name's floor, the 2FA column,
    /// the row actions and the card's own insets.
    static let heroTableFloor: CGFloat = 200 + 150 + 136 + 48
    /// The narrowest the column gets on a narrow page, before the table
    /// does.
    static let heroColumnMinimum: CGFloat = 228

    /// The board's 300pt column on a page with room for it, narrowed toward
    /// `heroColumnMinimum` on a page without, so the table keeps its 2FA
    /// codes and row controls (an 1100pt window measured the row menu cut by
    /// the card's edge beside a 300pt column).
    private func fitHeroColumnWidth() {
        guard let split = splitPage, heroColumn != nil else { return }
        let page = view.bounds.width
        guard page > 0 else { return }
        let room = page - HelmMetrics.pageGutter * 2 - HelmMetrics.s5 - Self.heroTableFloor
        let column = min(HelmHeroColumn.width, max(Self.heroColumnMinimum, floor(room)))
        let pane = HelmMetrics.pageGutter + column
        guard abs((split.preferredSidebarWidth ?? 0) - pane) > 0.5 else { return }
        split.sidebarItem.maximumThickness = pane
        split.preferredSidebarWidth = pane
    }

    private static func heroTitle(for selection: CredentialVaultSidebar.Selection) -> String {
        switch selection {
        case .all: return "All credentials"
        case .kind(let kind): return kind.pluralTitle
        case .twoFactor: return "2FA codes"
        case .category(let category): return category.title
        }
    }

    private static func heroSymbol(for selection: CredentialVaultSidebar.Selection) -> String {
        switch selection {
        case .all: return "square.grid.2x2.fill"
        case .kind(let kind): return kind.symbol
        case .twoFactor: return "clock.fill"
        case .category(let category): return category.symbol
        }
    }

    /// A row's press: show that collection.
    private func heroRowSelected(_ selection: CredentialVaultSidebar.Selection) {
        collectionFilter = selection
        noteInteraction()
        render()
    }

    /// The words at the column's top, from the store. `static` and pure, so
    /// the suite can assert them without a vault.
    static func heroHeadline(count: Int, twoFactor: Int) -> String {
        guard count > 0 else { return "No credentials yet." }
        let noun = count == 1 ? "1 credential" : "\(count) credentials"
        return twoFactor > 0 ? "\(noun), \(twoFactor) with live 2FA." : "\(noun)."
    }

    /// The auto-lock countdown, from the same idle clock `checkAutoLock`
    /// reads, or `nil` with auto-lock off.
    func heroAutoLockRing(now: Date = Date()) -> HelmHeroColumn.Ring? {
        let total = store.settings.autoLockSeconds
        guard total > 0 else { return nil }
        let left = max(0, Double(total) - now.timeIntervalSince(lastInteraction))
        let seconds = Int(left.rounded(.up))
        let label = String(format: "%d:%02d", seconds / 60, seconds % 60)
        return HelmHeroColumn.Ring(fraction: left / Double(total), label: label,
                                   // FA-UX-03: the backup's state is the
                                   // header's sync chip, just above.
                                   caption: "until auto-lock",
                                   spoken: "Locks in \(seconds / 60) minutes \(seconds % 60) seconds",
                                   state: .ok)
    }

    /// Fill the column: the header, the two sections and Lock now.
    ///
    /// Each row's count is scoped by the *search*, not by the collection -
    /// it says how many matches that collection holds right now, which is
    /// what makes the column navigation rather than a second copy of the
    /// filter.
    private func renderHeroColumn() {
        guard let column = heroColumn else { return }
        let matching = store.credentials.filter { $0.matches(query) }
        let twoFactor = store.credentials.filter { $0.totp != nil }.count
        let ring = heroAutoLockRing()
        let header = HelmHeroColumn.Header(
            symbol: "key.fill", kicker: "Secrets \u{00B7} Unlocked",
            headline: Self.heroHeadline(count: store.credentials.count, twoFactor: twoFactor),
            body: ring == nil ? "Auto-lock is off." : nil, ring: ring)
        func rows(_ selections: [CredentialVaultSidebar.Selection]) -> [NSView] {
            selections.compactMap { selection in
                let row = heroRows[CredentialVaultSidebar.rowID(for: selection)]
                row?.setCount("\(matching.filter(selection.includes).count)")
                row?.isSelected = selection == collectionFilter
                return row
            }
        }
        let kinds: [CredentialVaultSidebar.Selection] = [.all, .kind(.login), .twoFactor, .kind(.secureNote)]
        column.configure(header: header,
                         sections: [
                            .init(title: "Kinds", trailing: nil, views: rows(kinds)),
                            .init(title: "Collections", trailing: nil,
                                  views: rows(CredentialCategory.allCases.map { .category($0) })),
                         ],
                         foot: [heroLockButton],
                         tone: HelmModuleCard.HeroTone(colour: .themeAccent))
    }

    #if FM_SELFTESTS
    var debugHeroRows: [HelmHeroNavRow] {
        CredentialVaultSidebar.allSelections.compactMap { heroRows[CredentialVaultSidebar.rowID(for: $0)] }
    }
    var debugHeroLockButton: HelmButton { heroLockButton }
    var debugCollectionFilter: CredentialVaultSidebar.Selection { collectionFilter }
    #endif

    var inspectorContent: WorkspaceInspectorContent? {
        guard store.isUnlocked, selectedID != nil, let credential = inspector.credential else {
            return nil
        }
        var content = WorkspaceInspectorContent(title: credential.title, view: inspector)
        content.fillsPane = true
        return content
    }

    var inspectorEmptyText: (title: String, body: String) {
        ("No credential selected", "Select a credential to read its account, history and notes here.")
    }

    // MARK: The table

    /// Grouped by category, in the enum's own order, which is the mockup's
    /// order and stable regardless of what the captain has stored. Within a
    /// group, `VaultCredential.displayOrder` - the captain's own manual
    /// position, not alphabetical - is the default: "I should be able to sort
    /// anything irrespective of whether it's created first or last." Each
    /// row's line, controls and menu are read from one `row(for:)`, so they
    /// cannot say different things about a credential.
    private func renderTable() {
        let matching = filteredCredentials()
        guard !matching.isEmpty else {
            let hasAny = !store.credentials.isEmpty
            totpCells = [:]
            credentialTable.setRows([.empty(
                symbol: hasAny ? "magnifyingglass" : "lock.shield",
                title: hasAny ? "No matches" : "Your vault is empty",
                body: hasAny
                    ? "Nothing here matches that search or category. Try a different one."
                    : "Add your first credential and it will be encrypted, backed up to your private config repo, and one click from your clipboard.",
                action: hasAny ? nil : .init(title: "Add credential", symbol: "plus") { [weak self] in self?.addTapped() })],
                selecting: nil)
            return
        }
        var rows: [HelmDataTable.Row] = []
        var cells: [String: CredentialTOTPCell] = [:]
        let theme = ThemeManager.shared.theme
        let now = TOTPTicker.shared.now
        for category in CredentialCategory.allCases {
            let inCategory = matching.filter { $0.category == category }.sorted(by: VaultCredential.displayOrder)
            guard !inCategory.isEmpty else { continue }
            rows.append(.group("\(category.title) \u{00B7} \(inCategory.count)"))
            for credential in inCategory {
                let item = row(for: credential)
                let id = credential.id
                var tableRow = HelmDataTable.Row.record(id)
                var twoFactor = HelmDataTable.Cell.none
                if let config = credential.totp {
                    let cell = totpCells[id] ?? CredentialTOTPCell()
                    cell.onCopy = { [weak self] in self?.copyTOTPCode(id: id) }
                    cell.update(config, now: now, theme: theme)
                    cells[id] = cell
                    twoFactor = .view(cell)
                }
                tableRow.cells = [
                    "name": .title(item.title, subtitle: item.meta, subtitleIsCode: item.metaIsCode,
                                   symbol: item.symbol, tint: credential.category.tint, tintHex: nil),
                    "kind": .text(credential.kind.title),
                    "tags": .tags(credential.tags),
                    "twofa": twoFactor,
                    "used": .muted(credential.lastUsedAt.map { CredentialVaultFormat.relative($0) } ?? "Never"),
                ]
                tableRow.accessory = CredentialRowControls(requiresTouchID: item.requiresTouchID,
                                                           isRevealed: item.isRevealed,
                                                           reveal: item.reveal, copy: item.copy,
                                                           secretNoun: item.secretNoun, theme: theme)
                tableRow.menu = item.overflow.map {
                    HelmDataTable.Action(title: $0.title, symbol: $0.symbol, run: $0.run)
                }
                tableRow.activate = { [weak self] in
                    self?.selectCredential(id: id)
                    self?.onShowInspector?()
                }
                tableRow.reorderGroup = category.rawValue
                rows.append(tableRow)
            }
        }
        totpCells = cells
        credentialTable.setRows(rows, selecting: selectedID)
    }

    private func tickTableTOTP() {
        let theme = ThemeManager.shared.theme
        let now = TOTPTicker.shared.now
        for (id, cell) in totpCells {
            guard let config = store.credential(id: id)?.totp else { continue }
            cell.update(config, now: now, theme: theme)
        }
    }
}

// R2-UX-04: Add credential is the page's primary verb, the far-right filled
// button in the sidebar layout. It hides with the others while the vault is
// locked, and the toolbar follows its `isHidden`.
extension CredentialVaultController: WorkspacePrimaryActionProviding {
    var workspacePrimaryAction: NSView? { addButton }
}

// FA-UX-03: the vault's sync, as the header's one chip shows it. It says
// nothing about what the vault holds, so it shows locked or not.
extension CredentialVaultController: WorkspaceSyncStatusProviding {
    var workspaceSyncInput: SyncChipInput { store.gitSync.map { $0.status.chipInput } ?? .notSetUp }
}
