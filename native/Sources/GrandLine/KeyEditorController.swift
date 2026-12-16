// Grand Line - native macOS app.
//
// The New Key sheet (design report Section A1 + Section D Phase 2). Mirrors
// the real Termius keychain form: **Label**, then either **Generate**
// (Ed25519 default, RSA option, optional Passphrase) or **Import** (paste or
// drag-and-drop / file-picker a PEM / OpenSSH / PPK file), an optional
// **Certificate**, and a **derived, read-only** public key with a copy button
// - per the report's accuracy note, the real form has no separate "paste your
// public key" input, so this one doesn't either.
//
// This view never touches the Keychain or `SSHKeyStore` directly. On Save it
// hands the caller (`HostsController`'s Keys tab) either a freshly generated/
// imported `SSHKey` + raw private-key bytes + passphrase (create mode), or an
// updated `SSHKey` + an optional new passphrase (edit mode) - the same
// "editor computes, caller persists" split `HostEditorController` already uses.
//
// `fm/grandline-hosts-keys-form-redesign` moved this sheet onto the shared
// `HelmFormSheet` scaffold (`HelmForm.swift`) - unlike the other five editors,
// this one had never been migrated by the Phase 6 audit, and still carried an
// `NSGridView`, plain bezeled `NSTextField`/`NSTextView`s, and its own
// `ThemeManager` observer. Built against a captain-approved mockup
// (`data/grandline-hosts-keys-mockup/mockup.html`): a hero header (an
// accent-tinted icon tile beside the editable label, plus a real "Used by N
// hosts" subtitle in edit mode - computed from the real host list, never
// fabricated; there is no "Added today" because `SSHKey` has no creation
// timestamp, so that half of the mockup's subtitle was left out rather than
// invented), the Generate/Import segmented pair and the key-type pill
// (already `HelmSegmentedTabs`, unchanged), a monospace public-key preview, an
// accent-tinted Keychain-security note, and a read-only fingerprint field with
// a copy button. This is presentation only: `generateKey`/`verifyImport`/
// `loadImportFile`/`chooseImportFile`/`copyPublicKey`/`save`/`deleteKey`/
// `cancel` are byte-for-byte the same logic as before.

// **K7 and K8 of the Termius-style plan: the side panel.** In the sidebar
// layout this same controller is the key form in the shell's inspector
// (`presentation: .panel`), with no sheet: a key's label, its public key with
// Copy, its fingerprint, its passphrase and its certificate, and the hosts
// that use it as links to them (K6). The footer is Copy Public Key while
// nothing has changed, then Cancel and Save Key (C1); a new key's form
// offers generate, import a file and paste, with Cancel and Save Key. Return
// saves and Esc cancels. The floating bar keeps the sheet.
//
// **Key-1 of the Console / Add Host / Add Key board** (Helm 9.2.0) gave the
// panel the same language as the host form: a hero previewing the key's card
// (`RecordPreviewHeader`), sections as cards with raised wells, and the first
// question being how the key is added - Generate, Import, or a key pair
// already in ~/.ssh (`KeyPathChoices`, `SSHKeyDirectoryScan`). The third way
// is new; it lists `.pub` files and reads the private file only when one is
// picked, through the same verification Import has always used. A Keychain
// and Touch ID card says plainly where the private key lives.
//
// **Option A of the New Key dialog study** gave the sheet the same questions
// in two columns. Its old fixed layout sized itself to everything it held,
// so Import (941pt) pushed Cancel and Save Key under a 897pt window. The
// sheet is 720pt wide now and scrolls under a pinned header and footer. The
// left card adds the key: its name, the three ways in (Generate, Import, and
// a pair from ~/.ssh, which the sheet had lost) and that way's controls. The
// right card shows what will be saved: the key's card, its public key and
// fingerprint, the certificate behind a disclosure, and one Keychain line.
// The three ways share one box as tall as the tallest, so the sheet does not
// jump when the way changes, and the presenter caps the height to the window
// it drops from (`fitSheet(to:)`). Import is one drop zone that also opens
// the file chooser.

import AppKit

final class KeyEditorController: NSViewController, NSTextFieldDelegate {

    /// A sheet (the floating bar's), or the sidebar shell's inspector.
    enum Presentation {
        case sheet
        case panel
    }

    let presentation: Presentation

    /// The panel's menu beside Copy Public Key (Delete), the page's own.
    var panelMenu: [WorkspaceDetail.Action] = []
    /// K6: the hosts that use this key, linked to them in the panel.
    var panelHosts: [(id: UUID, label: String)] = []
    var onOpenHost: ((UUID) -> Void)?
    /// Something changed, or the form was saved or reset.
    var onDirtyChange: ((Bool) -> Void)?
    /// The panel's Cancel (or Esc).
    var onPanelCancel: (() -> Void)?
    /// Whether the form differs from what it opened with.
    private(set) var isDirty = false

    /// `nil` for a brand-new key; set for editing an existing one's label,
    /// certificate, and (optionally) passphrase. Edit mode never re-derives or
    /// re-stores the private key itself.
    private let editing: SSHKey?

    /// How many saved hosts currently reference this key (`Host.keyID`) - real,
    /// caller-computed data for the edit-mode hero subtitle. Always `0` for a
    /// brand-new key (nothing can reference it yet).
    private let usedByHostCount: Int

    /// Create mode: hands back the new key's metadata, its raw private-key
    /// bytes (for the caller to write to the Keychain), and the passphrase
    /// used (if any, so the caller can store it too).
    var onSave: ((SSHKey, Data, String?) -> Void)?
    /// Edit mode: hands back updated metadata and, only if the passphrase
    /// field was actually typed into, a new passphrase to store. `nil` means
    /// "leave the stored passphrase untouched."
    var onUpdate: ((SSHKey, String?) -> Void)?
    var onDelete: ((UUID) -> Void)?
    /// Fired when the sheet is dismissed via Cancel (not Save/Delete) - lets a
    /// caller that changed state just to open this sheet (the host editor's
    /// inline "+ New Key…", Fix 5) revert it.
    var onCancel: (() -> Void)?

    /// K2: which of New Key's ways in opened this editor. Generate with a
    /// type, an imported file (the file chooser opens at once), a pasted key
    /// (the paste field takes focus), or - for an existing key - its
    /// certificate. `nil` is the plain editor.
    enum Preset: Equatable {
        case generate(SSHKeyType)
        case importFile
        case paste
        case certificate
    }
    var preset: Preset?

    // MARK: Shared fields

    private let labelField = HelmTextField(placeholder: "e.g. Prod bastion key")
    private let certificateView = HelmTextView(height: 60, monospaced: true)
    /// Four lines: an Ed25519 key line wraps to four in a 300pt column (the
    /// sheet's card and the panel alike), and a 56pt well cut the last off.
    private let publicKeyView = HelmTextView(height: 76, monospaced: true)
    /// GL-14: an empty fingerprint says there is no key yet, never nothing.
    private let fingerprintField = HelmTextField(placeholder: "No key yet")
    private let statusLabel = KeyStatusLabel(wrappingLabelWithString: "")
    private var form: HelmFormSheet!
    private var saveButton: HelmButton!
    private weak var publicKeyCopyButton: HelmButton?
    private weak var fingerprintCopyButton: HelmButton?

    // MARK: Create-mode fields

    /// Generate-vs-Import and Ed25519-vs-RSA are both "pick one of two", and
    /// as stock `NSSegmentedControl`s they were the last two system-chrome
    /// controls on this sheet - the audit called this file "the single most
    /// system-chrome-dependent file in the app" (§4.5). They are the app's own
    /// `HelmSegmentedTabs` now (Phase 4's component), which is the same
    /// affordance in the theme's own colours. `.compact` for the type picker,
    /// which sits in a form grid row rather than above a panel.
    ///
    /// The sheet's three ways in, as wide as its card. The ids are
    /// `KeyPathChoices.Path`'s raw values; the panel hides this and asks
    /// with `choices` instead.
    private let modeSwitch = HelmSegmentedTabs(
        items: [.init(id: "generate", title: "Generate"), .init(id: "import", title: "Import"),
                .init(id: "existing", title: "From ~/.ssh")],
        selected: "generate")
    private let typeSwitch = HelmSegmentedTabs(
        items: [.init(id: SSHKeyType.ed25519.rawValue, title: SSHKeyType.ed25519.displayName),
                .init(id: SSHKeyType.rsa.rawValue, title: SSHKeyType.rsa.displayName)],
        selected: SSHKeyType.ed25519.rawValue,
        size: .compact)
    /// Edit mode's single passphrase field ("leave blank to keep current").
    /// `lazy` so its placeholder can read `editing` (set earlier in `init`).
    private lazy var passphraseField = HelmSecureTextField(
        placeholder: (editing?.hasPassphrase ?? false)
            ? (presentation == .panel ? "Keep current" : "Leave blank to keep current passphrase")
            : "Passphrase (optional)")
    /// Generate and Import each need their own passphrase control - one sets
    /// a passphrase on a brand-new key, the other supplies the existing one
    /// to decrypt - so, unlike every other create-mode field, this can't be a
    /// single shared `NSTextField` instance (a view can only live in one
    /// parent at a time; sharing one here silently detaches it from whichever
    /// panel built it first).
    private let generatePassphraseField = HelmSecureTextField(placeholder: "Optional")
    private let importPassphraseField = HelmSecureTextField(placeholder: "Only if the key is encrypted")
    private let importDropZone = KeyDropZone()
    private let importTextView = HelmTextView(height: 70, monospaced: true)
    private let generatePanel = NSView()
    private let importPanel = NSView()

    /// The last successfully generated/verified private-key bytes - `saveButton`
    /// stays disabled until this is non-nil, so a half-filled form can't be saved.
    /// T1: the two subprocess-backed actions and their busy state.
    private weak var generateButton: HelmButton?
    private weak var verifyButton: HelmButton?
    private weak var existingUseButton: HelmButton?

    // MARK: Key-1 (panel)

    /// How the key is being added. The sheet's segmented pair still drives it
    /// there; the panel's `choices` drive it here and add `.existing`.
    private var mode: KeyPathChoices.Path = .generate
    private let choices = KeyPathChoices()
    private lazy var preview = RecordPreviewHeader(tileSize: 40)
    private var publicKeyBox: NSView?
    private let existingPanel = NSView()
    private let existingPicker = HostKeyPicker()
    private let existingPassphraseField = HelmSecureTextField(placeholder: "If encrypted")
    private let existingEmptyLabel = NSTextField(wrappingLabelWithString: "")
    private let existingNote = NSTextField(wrappingLabelWithString:
        "Grand Line copies the private key into the Keychain. The file in ~/.ssh is left as it is.")
    private let existingFolderLabel = NSTextField(labelWithString: "")
    /// The pairs the last scan listed, by the picker row's id.
    private var existingPairs: [UUID: LocalKeyPair] = [:]
    private let footerHint: NSTextField = {
        let label = NSTextField(wrappingLabelWithString: "")
        label.font = HelmType.caption()
        label.maximumNumberOfLines = 2
        label.isHidden = true
        return label
    }()
    private lazy var panelFooterColumn: NSStackView = {
        let column = NSStackView(views: [footerHint, panelFooter])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s2
        panelFooter.translatesAutoresizingMaskIntoConstraints = false
        panelFooter.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }()

    static let keychainExplanation = "The private key is stored only in the macOS Keychain, on this Mac only, "
        + "never synced to iCloud. Touch ID or your Mac password unlocks it when a host connects with it. "
        + "Hosts refer to this key by its id, so no host file ever contains key material."

    // MARK: The sheet (Option A)

    /// Wide enough for two columns, and well inside the 960pt minimum window.
    static let sheetWidth: CGFloat = 720
    /// The sheet's field column. `HelmFormSheet` prefers its column at this
    /// width at `.defaultHigh`, above the window's own hold (gotcha (13)), so
    /// a column wider than the scroll view's clip view widens the whole
    /// sheet rather than yielding. A legacy scroller ("Show scroll bars:
    /// Always", or a mouse attached) takes its track out of the clip view,
    /// so the column gives that width back. Measured on CI's runner, which
    /// shows scroll bars always: 731pt instead of 720pt without this.
    static var sheetColumnWidth: CGFloat {
        let track = NSScroller.preferredScrollerStyle == .legacy
            ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
        return sheetWidth - 2 * HelmMetrics.s5 - track
    }
    /// How far short of the parent window's content the sheet stops, so its
    /// footer always sits inside the window.
    static let sheetMargin: CGFloat = 20
    /// The shortest the cap may make the sheet: the header, the footer and a
    /// little of the cards between them.
    static let minimumSheetHeight: CGFloat = 320
    /// The sheet's one Keychain line (said once, in the right card).
    static let keychainLine = "Only this Mac\u{2019}s Keychain holds the private key. "
        + "Touch ID or your Mac password unlocks it when a host connects."
    /// What both ways in need, measured once at load (`measureSheetHeight`).
    private(set) var naturalSheetHeight: CGFloat = 0
    /// `setFooter`'s prose hint, which the sheet keeps current.
    private weak var sheetFooterHint: NSTextField?
    private lazy var certificateDisclosure = HelmButton(title: "Add a certificate (optional)", variant: .quiet,
                                                        size: .small, symbol: "plus", target: self,
                                                        action: #selector(showCertificate))
    private var certificateDisclosureRow: NSView?
    /// The two cards, inside the form's scroll view.
    private weak var sheetRow: NSView?
    /// The box the three ways share.
    private weak var waysBox: NSView?
    /// The ~/.ssh list's hold on the ways' box, on only while it shows.
    private var existingFloor: NSLayoutConstraint?
    private var certificateFieldRow: NSView?
    private let keychainLineLabel = NSTextField(wrappingLabelWithString: KeyEditorController.keychainLine)
    private let keychainLineIcon = NSImageView()

    /// Where the "From ~/.ssh" path looks (`SSHKeyDirectoryScan.defaultDirectory`).
    static var sshDirectory: URL {
        #if FM_SELFTESTS
        if let debugSSHDirectory { return debugSSHDirectory }
        #endif
        return SSHKeyDirectoryScan.defaultDirectory()
    }
    #if FM_SELFTESTS
    static var debugSSHDirectory: URL?
    /// Stands in for the file chooser in a suite.
    static var debugChooseFileHook: (() -> Void)?
    #endif
    private var workInFlight = 0
    private let spinner = HelmProgressBar.inlineActivity(hue: RailDestination.hosts.domainHue)

    private var pendingPrivateKey: Data?
    private var pendingPublicKeyLine: String?
    private var pendingFingerprint: String?
    private var pendingType: SSHKeyType = .ed25519
    /// The passphrase in effect for `pendingPrivateKey`, captured at the moment
    /// generate/verify succeeded - not re-read from a field at save time, since
    /// which field is authoritative depends on which mode produced the key.
    private var pendingPassphrase: String?

    // MARK: Init

    init(key: SSHKey?, usedByHostCount: Int = 0, presentation: Presentation = .sheet) {
        self.presentation = presentation
        self.editing = key
        self.usedByHostCount = usedByHostCount
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: Layout

    /// Labels carrying `HelmTheme.mutedInk` instead of a fixed system grey -
    /// see `MutedInkLabels` for why a system grey is wrong here (audit §5.3).
    /// Only the drop-zone hint and the edit-mode read-only type label live
    /// outside the `HelmFormSheet` API (which re-tints its own labels), so
    /// this registry only ever has those two in it.
    private let mutedLabels = MutedInkLabels()
    /// Which hue `statusLabel` is currently showing, so a theme change can
    /// re-derive its colour rather than leaving the previous theme's.
    private var statusTone: HelmTint = .critical

    override func loadView() {
        let panel = presentation == .panel
        let form = HelmFormSheet(title: editing == nil ? "New Key" : "Edit Key",
                                 scrolls: true,
                                 maxContentWidth: panel ? Self.panelContentWidth : Self.sheetColumnWidth,
                                 domainHue: RailDestination.hosts.domainHue,
                                 chrome: panel ? .panel : .sheet,
                                 sectionStyle: .cards, wellSurface: .raised)
        self.form = form
        view = form
        form.onApplyTheme = { [weak self] theme in
            guard let self else { return }
            self.mutedLabels.apply(theme)
            self.importDropZone.applyTheme(theme)
            self.modeSwitch.applyTheme(theme)
            self.typeSwitch.applyTheme(theme)
            self.applyStatusTone(theme)
            self.existingEmptyLabel.textColor = HelmTheme.mutedInk(theme)
            self.existingFolderLabel.textColor = HelmTheme.mutedInk(theme)
            self.keychainLineIcon.contentTintColor = HelmTheme.mutedInk(theme)
            self.refreshPanelFooter()
        }
        if panel { buildPanelForm(form) } else { buildSheetForm(form) }
        statusLabel.isHidden = statusLabel.stringValue.isEmpty
        updateSaveEnabled()
        applyPresetMode()
        form.refreshTheme()
        if !panel { naturalSheetHeight = measureSheetHeight(form) }
    }

    /// Option A: the key is added in the left card and checked in the right
    /// one, under a pinned header and over a pinned footer.
    private func buildSheetForm(_ form: HelmFormSheet) {
        form.autoresizingMask = [.width, .height]
        labelField.stringValue = editing?.label ?? ""
        labelField.delegate = self
        let ways: NSView = editing.map { buildEditLayout(for: $0) } ?? buildSheetWays()
        let addCard = KeySheetColumn(number: "01", title: editing == nil ? "Add the key" : "The key",
                                 views: [form.labelledField("Name", labelField), ways],
                                 wrapping: [(statusLabel, 0), (existingEmptyLabel, 0), (existingNote, 0)])
        let resultCard = KeySheetColumn(number: "02", title: editing == nil ? "What you will save" : "What is saved",
                                  views: buildSheetResult(form),
                                  wrapping: [(keychainLineLabel, Self.keychainIconSide + HelmMetrics.s2)])
        let row = KeySheetColumn.row(addCard, resultCard)
        sheetRow = row
        form.addRow(row)
        for field in [labelField, generatePassphraseField, importPassphraseField, existingPassphraseField,
                      passphraseField] as [NSView] {
            (field as? HelmTextField)?.domainHue = RailDestination.hosts.domainHue
            (field as? HelmSecureTextField)?.domainHue = RailDestination.hosts.domainHue
        }
        importTextView.domainHue = RailDestination.hosts.domainHue
        certificateView.domainHue = RailDestination.hosts.domainHue
        let footer = form.setFooter(target: self,
                                    confirmTitle: "Save Key",
                                    confirm: #selector(save),
                                    cancel: #selector(cancel),
                                    delete: editing == nil ? nil : (title: "Delete", action: #selector(deleteKey)),
                                    hint: Self.waitingWords(for: .generate))
        saveButton = footer.confirm
        // `hint:` is the footer row's first view, and the sheet keeps it
        // saying what Save Key is waiting for. `ConnectionFormsWindowChecks`
        // reads it back through the form's own geometry, so a change to
        // `setFooter`'s shape fails there by name.
        sheetFooterHint = (footer.confirm.superview as? NSStackView)?.arrangedSubviews.first as? NSTextField
        form.setSubtitle(editing == nil ? "Add a key on the left. Check what you will save on the right."
                                        : "Private key material never leaves the Keychain.")
        refreshPreview()
    }

    /// The left card's ways in: the switch, then the chosen way's controls.
    /// The ways share one box as tall as Generate and Import's taller one,
    /// so the card keeps its height between them - a hidden view still takes
    /// part in layout (gotcha (15)), which is what makes that work. The
    /// ~/.ssh list is as long as the folder is, so it sets the box's height
    /// only while it shows, and a long one scrolls rather than leaving a gap
    /// under the other two.
    private func buildSheetWays() -> NSView {
        prepareCreateParts()
        let box = NSView()
        box.translatesAutoresizingMaskIntoConstraints = false
        var constraints: [NSLayoutConstraint] = []
        for panel in [generatePanel, importPanel, existingPanel] {
            box.addSubview(panel)
            let floor = box.bottomAnchor.constraint(greaterThanOrEqualTo: panel.bottomAnchor)
            constraints += [
                panel.leadingAnchor.constraint(equalTo: box.leadingAnchor),
                panel.trailingAnchor.constraint(equalTo: box.trailingAnchor),
                panel.topAnchor.constraint(equalTo: box.topAnchor),
            ]
            if panel === existingPanel { existingFloor = floor } else { constraints.append(floor) }
        }
        let hug = box.heightAnchor.constraint(equalToConstant: 0)
        hug.priority = .defaultLow
        NSLayoutConstraint.activate(constraints + [hug])
        waysBox = box
        // At its own width: stretched, the pills' words sit at their left
        // edges rather than in the middle.
        let switchRow = NSStackView(views: [modeSwitch, NSView()])
        switchRow.orientation = .horizontal
        switchRow.distribution = .fill
        switchRow.arrangedSubviews[1].setContentHuggingPriority(.defaultLow, for: .horizontal)
        let how = form.labelledField("How", switchRow)
        let stack = NSStackView(views: [how, box, statusLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s3
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [how, box, statusLabel] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }

    static let keychainIconSide: CGFloat = 14

    /// The right card: the key's card, its public key and fingerprint, the
    /// certificate behind a disclosure, and the one Keychain line.
    private func buildSheetResult(_ form: HelmFormSheet) -> [NSView] {
        let publicKey = form.labelledField("Public key", publicKeyBox ?? buildPublicKeyPreview())
        let fingerprint = form.labelledField("Fingerprint", buildFingerprintRow())
        let certificateField = form.labelledField("Certificate (optional)", certificateView)
        certificateFieldRow = certificateField
        let disclosure = NSStackView(views: [certificateDisclosure, NSView()])
        disclosure.orientation = .horizontal
        disclosure.distribution = .fill
        disclosure.arrangedSubviews[1].setContentHuggingPriority(.defaultLow, for: .horizontal)
        certificateDisclosure.setContentHuggingPriority(.required, for: .horizontal)
        certificateDisclosureRow = disclosure
        let hasCertificate = !(editing?.certificate ?? "").isEmpty || preset == .certificate
        certificateField.isHidden = !hasCertificate
        disclosure.isHidden = hasCertificate

        keychainLineIcon.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: HelmType.scaled(11), weight: .medium))
        keychainLineIcon.translatesAutoresizingMaskIntoConstraints = false
        keychainLineLabel.font = HelmType.caption()
        mutedLabels.add(keychainLineLabel)
        let lock = NSStackView(views: [keychainLineIcon, keychainLineLabel])
        lock.orientation = .horizontal
        lock.alignment = .top
        lock.spacing = HelmMetrics.s2
        lock.distribution = .fill
        NSLayoutConstraint.activate([
            keychainLineIcon.widthAnchor.constraint(equalToConstant: Self.keychainIconSide),
            keychainLineIcon.topAnchor.constraint(equalTo: lock.topAnchor, constant: 1),
        ])
        keychainLineIcon.setContentHuggingPriority(.required, for: .horizontal)
        keychainLineIcon.setContentCompressionResistancePriority(.required, for: .horizontal)
        return [preview, publicKey, fingerprint, disclosure, certificateField, lock]
    }

    /// Fit the sheet to what both ways need, capped to the window it drops
    /// from less `sheetMargin`, so Cancel and Save Key are always on screen.
    /// The body scrolls under the pinned footer when the cap bites. Call
    /// before presenting.
    func fitSheet(to parent: NSWindow?) {
        guard presentation == .sheet else { return }
        _ = view
        let height = Self.cappedSheetHeight(natural: naturalSheetHeight,
                                            parentContentHeight: parent?.contentLayoutRect.height)
        view.setFrameSize(NSSize(width: Self.sheetWidth, height: height))
    }

    static func cappedSheetHeight(natural: CGFloat, parentContentHeight: CGFloat?) -> CGFloat {
        guard let parentContentHeight else { return natural }
        return max(minimumSheetHeight, min(natural, parentContentHeight - sheetMargin))
    }

    /// The sheet's height with nothing scrolled away: laid out very tall,
    /// its chrome is everything that is not the scroll view, and the body is
    /// the scroll view's document.
    private func measureSheetHeight(_ form: HelmFormSheet) -> CGFloat {
        form.setFrameSize(NSSize(width: Self.sheetWidth, height: 2000))
        form.layoutSubtreeIfNeeded()
        let height: CGFloat
        if let scroll = sheetRow?.enclosingScrollView, let document = scroll.documentView {
            height = (form.bounds.height - scroll.frame.height + document.frame.height).rounded(.up)
        } else {
            height = 600
        }
        form.setFrameSize(NSSize(width: Self.sheetWidth, height: height))
        form.layoutSubtreeIfNeeded()
        return height
    }

    @objc private func showCertificate() {
        certificateDisclosureRow?.isHidden = true
        certificateFieldRow?.isHidden = false
        view.window?.makeFirstResponder(certificateView.textView)
    }

    /// Key-1's side panel: the key's card on a hero, how it is being added,
    /// its details, what it produces, and where it lives.
    private func buildPanelForm(_ form: HelmFormSheet) {
        form.setPanelHeader(preview)
        labelField.stringValue = editing?.label ?? ""
        var number = 0
        func next() -> String {
            number += 1
            return String(format: "%02d", number)
        }
        let stack: NSStackView
        if let key = editing {
            stack = buildEditLayout(for: key)
        } else {
            stack = buildCreateLayout()
            modeSwitch.isHidden = true
            choices.onSelect = { [weak self] path in self?.setMode(path) }
            typeSwitch.onSelect = { [weak self] _ in self?.refreshPreview() }
            form.addSection("How do you want to add it?", number: next())
            form.addRow(choices)
        }
        form.addSection("Details", number: next())
        form.addField("Name", labelField)
        form.addRow(stack)
        form.addSection("Public key", number: next())
        if let publicKeyBox { form.addRow(publicKeyBox) }
        form.addField("Fingerprint", buildFingerprintRow())
        form.addField("Certificate (optional)", certificateView)
        form.addSection("Keychain and Touch ID", number: next())
        form.addInfoCard(symbol: "lock.fill", text: Self.keychainExplanation)
        labelField.delegate = self
        passphraseField.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(certificateChanged),
                                               name: NSText.didChangeNotification, object: certificateView.textView)
        if editing != nil, !panelHosts.isEmpty { buildHostLinks() }
        form.setPanelFooter(panelFooterColumn)
        saveButton = panelSaveButton
        refreshPreview()
        refreshPanelFooter()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        switch preset {
        case .paste?: view.window?.makeFirstResponder(importTextView.textView)
        case .certificate?: view.window?.makeFirstResponder(certificateView.textView)
        case .importFile?:
            view.window?.makeFirstResponder(labelField)
            // After the sheet is up, so the chooser is not stacked on a
            // half-presented sheet.
            DispatchQueue.main.async { [weak self] in self?.chooseImportFile() }
        default: view.window?.makeFirstResponder(labelField)
        }
    }

    /// K2: put the create form in the mode its preset names. Moves the two
    /// switches without firing them, then runs the same `modeChanged` a
    /// click does.
    private func applyPresetMode() {
        guard editing == nil, let preset else { return }
        switch preset {
        case .generate(let type):
            typeSwitch.select(type.rawValue)
            setMode(.generate)
        case .importFile, .paste:
            setMode(.importKey)
        case .certificate:
            return
        }
    }

    private func setMode(_ path: KeyPathChoices.Path) {
        mode = path
        modeSwitch.select(path.rawValue)
        choices.select(path)
        modeChanged()
    }

    // MARK: Create layout (Generate / Import)

    /// What the panel and the sheet both build for a new key: the three ways'
    /// controls, the public key preview and the status line.
    private func prepareCreateParts() {
        modeSwitch.onSelect = { [weak self] id in self?.setMode(KeyPathChoices.Path(rawValue: id) ?? .generate) }

        buildGeneratePanel()
        buildImportPanel()
        buildExistingPanel()
        importPanel.isHidden = true
        existingPanel.isHidden = true

        certificateView.string = ""

        publicKeyBox = buildPublicKeyPreview()

        statusLabel.font = HelmType.caption()
        setStatusTone(.critical)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        updateSaveEnabled()
    }

    /// The panel's create controls, under its "How do you want to add it?"
    /// choices.
    private func buildCreateLayout() -> NSStackView {
        prepareCreateParts()
        let stack = NSStackView(views: [
            modeSwitch, generatePanel, importPanel, existingPanel, statusLabel,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s4
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            generatePanel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            importPanel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            existingPanel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            statusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        stack.setCustomSpacing(HelmMetrics.s2, after: modeSwitch)
        return stack
    }

    private func buildGeneratePanel() {
        let generate = HelmButton(title: "Generate", variant: .primary, target: self, action: #selector(generateKey))
        generateButton = generate

        let fieldsRow = NSStackView(views: [
            form.labelledField("Key type", typeSwitch),
            form.labelledField("Passphrase", generatePassphraseField),
        ])
        fieldsRow.orientation = .horizontal
        fieldsRow.distribution = .fillEqually
        fieldsRow.alignment = .top
        fieldsRow.spacing = HelmMetrics.s3 - 2
        fieldsRow.translatesAutoresizingMaskIntoConstraints = false

        // T1: the spinner lives beside Generate (the slower of the two
        // actions) and is shown for whichever action is running.
        let generateRow = NSStackView(views: [NSView(), spinner, generate])
        generateRow.orientation = .horizontal
        generateRow.distribution = .fill
        generateRow.translatesAutoresizingMaskIntoConstraints = false
        generateRow.arrangedSubviews[0].setContentHuggingPriority(.defaultLow, for: .horizontal)

        let stack = NSStackView(views: [fieldsRow, generateRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s3
        stack.translatesAutoresizingMaskIntoConstraints = false

        generatePanel.translatesAutoresizingMaskIntoConstraints = false
        generatePanel.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: generatePanel.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: generatePanel.trailingAnchor),
            stack.topAnchor.constraint(equalTo: generatePanel.topAnchor),
            stack.bottomAnchor.constraint(equalTo: generatePanel.bottomAnchor),
            fieldsRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            generateRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    private func buildImportPanel() {
        // One drop zone for a file, dropped or chosen: it opens the file
        // chooser when clicked, so there is no separate file button.
        importDropZone.onDropFile = { [weak self] url in self?.loadImportFile(url) }
        importDropZone.onChoose = { [weak self] in self?.chooseImportFile() }

        let pasteField = form.labelledField("Or paste it", importTextView)

        let verify = HelmButton(title: "Verify", variant: .secondary, target: self, action: #selector(verifyImport))
        verifyButton = verify
        let verifyRow = NSStackView(views: [form.labelledField("Passphrase", importPassphraseField), verify])
        verifyRow.orientation = .horizontal
        verifyRow.alignment = .bottom
        verifyRow.spacing = HelmMetrics.s3 - 2
        verifyRow.translatesAutoresizingMaskIntoConstraints = false
        verify.setContentHuggingPriority(.required, for: .horizontal)

        let stack = NSStackView(views: [importDropZone, pasteField, verifyRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s3
        stack.translatesAutoresizingMaskIntoConstraints = false

        importPanel.translatesAutoresizingMaskIntoConstraints = false
        importPanel.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: importPanel.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: importPanel.trailingAnchor),
            stack.topAnchor.constraint(equalTo: importPanel.topAnchor),
            stack.bottomAnchor.constraint(equalTo: importPanel.bottomAnchor),
            importDropZone.widthAnchor.constraint(equalTo: stack.widthAnchor),
            pasteField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            verifyRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    // MARK: Edit layout

    private func buildEditLayout(for key: SSHKey) -> NSStackView {
        let typeLabel = NSTextField(labelWithString: key.type.displayName)
        typeLabel.translatesAutoresizingMaskIntoConstraints = false
        mutedLabels.add(typeLabel)

        publicKeyView.string = key.publicKey
        publicKeyBox = buildPublicKeyPreview()
        fingerprintField.stringValue = key.fingerprint
        pendingPublicKeyLine = key.publicKey
        pendingFingerprint = key.fingerprint
        pendingType = key.type

        certificateView.string = key.certificate ?? ""

        let fieldsRow = NSStackView(views: [
            form.labelledField("Type", typeLabel),
            form.labelledField("Passphrase", passphraseField),
        ])
        fieldsRow.orientation = .horizontal
        fieldsRow.distribution = .fillEqually
        fieldsRow.alignment = .top
        fieldsRow.spacing = HelmMetrics.s3 - 2
        fieldsRow.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.font = HelmType.caption()
        setStatusTone(.critical)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false

        let stack = NSStackView(views: [fieldsRow, statusLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s3
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            fieldsRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            statusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        return stack
    }

    // MARK: Public key preview + fingerprint

    private func buildPublicKeyPreview() -> NSView {
        publicKeyView.textView.isEditable = false
        let copy = HelmButton(title: "Copy", variant: .secondary, size: .small,
                              target: self, action: #selector(copyPublicKey))
        publicKeyCopyButton = copy
        let footer = NSStackView(views: [NSView(), copy])
        footer.orientation = .horizontal
        footer.distribution = .fill
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.arrangedSubviews[0].setContentHuggingPriority(.defaultLow, for: .horizontal)
        copy.setContentHuggingPriority(.required, for: .horizontal)

        let stack = NSStackView(views: [publicKeyView, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s1
        stack.translatesAutoresizingMaskIntoConstraints = false
        footer.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        // Key-1: the preview takes the stack's full width. Without this the
        // `.leading` stack sized the text view to its intrinsic width - none -
        // so the well drew no box at all and the public key band read as
        // empty space with a Copy button floating under it.
        publicKeyView.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    /// A read-only, monospaced fingerprint field with a trailing copy icon
    /// button - the mockup's `.fp-copy` row. Separate from the public key
    /// box's own "Copy" button above (unchanged, pre-existing behaviour) -
    /// this one copies the fingerprint specifically, the mockup's own ask.
    private func buildFingerprintRow() -> NSView {
        fingerprintField.isEditable = false
        fingerprintField.font = HelmType.code()
        // Read-only, so it truncates in the middle like the key's card does
        // rather than scrolling and clipping a glyph at its edge.
        fingerprintField.cell?.isScrollable = false
        fingerprintField.cell?.wraps = false
        fingerprintField.lineBreakMode = .byTruncatingMiddle
        let copy = HelmButton(symbol: "doc.on.doc", variant: .secondary, size: .small,
                              target: self, action: #selector(copyFingerprint))
        copy.toolTip = "Copy fingerprint"
        fingerprintCopyButton = copy
        let row = NSStackView(views: [fingerprintField, copy])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        row.spacing = HelmMetrics.s2
        row.translatesAutoresizingMaskIntoConstraints = false
        copy.setContentHuggingPriority(.required, for: .horizontal)
        copy.setContentCompressionResistancePriority(.required, for: .horizontal)
        return row
    }

    // MARK: Actions - Generate

    private func modeChanged() {
        generatePanel.isHidden = mode != .generate
        importPanel.isHidden = mode != .importKey
        existingPanel.isHidden = mode != .existing
        existingFloor?.isActive = mode == .existing
        if mode == .existing { reloadExistingPairs() }
        statusLabel.stringValue = ""
        refreshPreview()
        updateSaveEnabled()
    }

    /// T1: `SSHKeyGenerator.generate` runs several `ssh-keygen` subprocesses
    /// with a 60s timeout each, and this used to call it straight from the
    /// button action - so an RSA-4096 generation was a guaranteed ~1s+
    /// beachball and a wedged `ssh-keygen` froze the whole app for up to a
    /// minute. Every sibling subprocess caller in this app already hops off
    /// main (GL-25 did exactly this for the connect-time key path); the editor
    /// path never did.
    @objc private func generateKey() {
        let label = labelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { flagName(); return }
        let type = SSHKeyType(rawValue: typeSwitch.selected) ?? .ed25519
        let passphrase = generatePassphraseField.stringValue
        beginWork(statusText: "Generating a \(type.displayName) key\u{2026}")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try SSHKeyGenerator.generate(type: type, label: label, passphrase: passphrase) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.endWork()
                switch result {
                case .success(let generated):
                    self.pendingPrivateKey = generated.privateKey
                    self.pendingPublicKeyLine = generated.publicKeyLine
                    self.pendingFingerprint = generated.fingerprint
                    self.pendingType = type
                    self.pendingPassphrase = passphrase.isEmpty ? nil : passphrase
                    self.publicKeyView.string = generated.publicKeyLine
                    self.fingerprintField.stringValue = generated.fingerprint
                    self.setStatusTone(.good)
                    self.statusLabel.stringValue = "Generated a new \(type.displayName) key."
                    self.fieldsChanged()
                    self.refreshPreview()
                case .failure(let error):
                    self.setStatusTone(.critical)
                    self.statusLabel.stringValue = error.localizedDescription
                }
                self.updateSaveEnabled()
            }
        }
    }

    // MARK: T1 - the shared busy state for the two subprocess-backed actions

    /// Disables both actions and shows a spinner. Both are keyed off one
    /// counter rather than a bool so a Verify started while a Generate is
    /// still running cannot re-enable the buttons early.
    private func beginWork(statusText: String) {
        workInFlight += 1
        generateButton?.isEnabled = false
        verifyButton?.isEnabled = false
        existingUseButton?.isEnabled = false
        spinner.isHidden = false
        spinner.startAnimation()
        setStatusTone(.neutral)
        statusLabel.stringValue = statusText
        updateSaveEnabled()
    }

    private func endWork() {
        workInFlight = max(0, workInFlight - 1)
        guard workInFlight == 0 else { return }
        generateButton?.isEnabled = true
        verifyButton?.isEnabled = true
        updateExistingButton()
        spinner.stopAnimation()
        spinner.isHidden = true
    }

    // MARK: Actions - Import

    @objc private func chooseImportFile() {
        #if FM_SELFTESTS
        // A suite cannot answer a modal chooser: it counts the request.
        if let hook = Self.debugChooseFileHook { hook(); return }
        #endif
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a private key file (PEM or OpenSSH)."
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        if panel.runModal() == .OK, let url = panel.url {
            loadImportFile(url)
        }
    }

    private func loadImportFile(_ url: URL) {
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
            statusLabel.stringValue = "Couldn't read that file as text."
            return
        }
        importTextView.string = text
        verifyImport()
    }

    /// T1: `SSHKeyGenerator.inspect` shells out the same way `generate` does -
    /// off main, for the same reason.
    @objc private func verifyImport() {
        let text = importTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            statusLabel.stringValue = "Paste a private key, or drop/import a key file."
            return
        }
        verify(text: text, passphrase: importPassphraseField.stringValue)
    }

    /// Check a private key with `ssh-keygen -y` off the main thread, and hold
    /// it for Save if it is good. Import and "From ~/.ssh" both end here.
    private func verify(text: String, passphrase: String) {
        guard let data = text.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8) else { return }
        beginWork(statusText: "Verifying\u{2026}")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try SSHKeyGenerator.inspect(privateKey: data, passphrase: passphrase) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.endWork()
                switch result {
                case .success(let imported):
                    self.pendingPrivateKey = data
                    self.pendingPublicKeyLine = imported.publicKeyLine
                    self.pendingFingerprint = imported.fingerprint
                    self.pendingType = imported.type
                    self.pendingPassphrase = passphrase.isEmpty ? nil : passphrase
                    self.publicKeyView.string = imported.publicKeyLine
                    self.fingerprintField.stringValue = imported.fingerprint
                    self.statusLabel.stringValue = "Verified \(imported.type.displayName) key."
                    self.setStatusTone(.good)
                    self.fieldsChanged()
                case .failure(let error):
                    self.pendingPrivateKey = nil
                    self.setStatusTone(.critical)
                    self.statusLabel.stringValue = error.localizedDescription
                }
                self.updateSaveEnabled()
                self.refreshPreview()
            }
        }
    }

    // MARK: From ~/.ssh (Key-1)

    private func buildExistingPanel() {
        existingPicker.showsActions = false
        existingPicker.setAccessibilityLabel("Key pairs in ~/.ssh")
        existingPicker.onSelect = { [weak self] _ in
            self?.statusLabel.stringValue = ""
            self?.updateExistingButton()
        }
        existingFolderLabel.font = HelmType.code()
        existingFolderLabel.lineBreakMode = .byTruncatingMiddle
        existingEmptyLabel.font = HelmType.caption()
        existingEmptyLabel.isHidden = true
        let use = HelmButton(title: "Use This Key", variant: .primary, target: self, action: #selector(useExistingKey))
        existingUseButton = use
        let passphraseRow = NSStackView(views: [form.labelledField("Passphrase", existingPassphraseField), use])
        passphraseRow.orientation = .horizontal
        passphraseRow.alignment = .bottom
        passphraseRow.spacing = HelmMetrics.s3 - 2
        passphraseRow.translatesAutoresizingMaskIntoConstraints = false
        use.setContentHuggingPriority(.required, for: .horizontal)
        let note = existingNote
        note.font = HelmType.caption()
        mutedLabels.add(note)
        let stack = NSStackView(views: [existingFolderLabel, existingPicker, existingEmptyLabel, passphraseRow, note])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s3
        stack.translatesAutoresizingMaskIntoConstraints = false
        existingPanel.translatesAutoresizingMaskIntoConstraints = false
        existingPanel.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: existingPanel.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: existingPanel.trailingAnchor),
            stack.topAnchor.constraint(equalTo: existingPanel.topAnchor),
            stack.bottomAnchor.constraint(equalTo: existingPanel.bottomAnchor),
            existingFolderLabel.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
            existingPicker.widthAnchor.constraint(equalTo: stack.widthAnchor),
            existingEmptyLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            passphraseRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
            note.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        existingEmptyLabel.preferredMaxLayoutWidth = Self.panelContentWidth - 2 * HelmFormSheet.sectionCardPadding
        note.preferredMaxLayoutWidth = existingEmptyLabel.preferredMaxLayoutWidth
    }

    /// List the folder again. Only `.pub` files are read here.
    private func reloadExistingPairs() {
        let directory = Self.sshDirectory
        existingFolderLabel.stringValue = (directory.path as NSString).abbreviatingWithTildeInPath
        let pairs = SSHKeyDirectoryScan.scan(directory)
        existingPairs = [:]
        let options: [HostKeyPicker.Option] = (pairs ?? []).map { pair in
            let id = UUID()
            existingPairs[id] = pair
            return .init(id: id, title: pair.name, detail: "\(pair.typeName) \u{00B7} \(Self.shortFingerprint(pair.fingerprint))",
                         touchID: false)
        }
        existingPicker.setOptions(options, selected: nil)
        if pairs == nil {
            existingEmptyLabel.stringValue = "This folder could not be read. Import the key file instead."
        } else {
            existingEmptyLabel.stringValue = "No key pairs here. A pair is a private key with its .pub file beside it."
        }
        existingEmptyLabel.isHidden = !options.isEmpty
        existingPicker.isHidden = options.isEmpty
        updateExistingButton()
    }

    static func shortFingerprint(_ fingerprint: String) -> String {
        guard fingerprint.count > 22 else { return fingerprint }
        return String(fingerprint.prefix(14)) + "\u{2026}" + String(fingerprint.suffix(4))
    }

    private func updateExistingButton() {
        existingUseButton?.isEnabled = existingPicker.selectedID != nil && workInFlight == 0
    }

    /// Read the picked pair's private file - the first and only time it is
    /// read - and verify it the way Import does.
    @objc private func useExistingKey() {
        guard let id = existingPicker.selectedID, let pair = existingPairs[id] else {
            setStatusTone(.critical)
            statusLabel.stringValue = "Pick a key pair first."
            return
        }
        guard let data = try? Data(contentsOf: pair.privateKeyURL), let text = String(data: data, encoding: .utf8) else {
            setStatusTone(.critical)
            statusLabel.stringValue = "Couldn\u{2019}t read \(pair.name) as text."
            return
        }
        if labelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            labelField.stringValue = pair.name
        }
        verify(text: text, passphrase: existingPassphraseField.stringValue)
    }

    /// Key-1's hero: the key's card from what the form holds now.
    private func refreshPreview() {
        guard isViewLoaded else { return }
        let hasKey = editing != nil || pendingPrivateKey != nil
        publicKeyCopyButton?.isEnabled = hasKey
        fingerprintCopyButton?.isEnabled = hasKey
        let theme = ThemeManager.shared.theme
        preview.tile.configure(symbol: "key.fill", tint: .warn, pointSize: HelmType.scaled(17))
        preview.tile.applyTheme(theme)
        let label = labelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let type: SSHKeyType?
        if let editing {
            type = editing.type
        } else if pendingPrivateKey != nil {
            type = pendingType
        } else {
            type = mode == .generate ? SSHKeyType(rawValue: typeSwitch.selected) : nil
        }
        // GL-14: not a blank line. Short, because the card's subtitle is
        // one mono line about 30 characters wide, and the footer already
        // says what to do next.
        let waiting = "No fingerprint yet"
        let kicker: String
        if editing != nil {
            kicker = "SSH key"
        } else {
            kicker = pendingPrivateKey == nil ? "New key \u{00B7} not saved yet" : "New key \u{00B7} ready to save"
        }
        let hosts = usedByHostCount == 1 ? "Used by 1 host" : "Used by \(usedByHostCount) hosts"
        preview.update(.init(kicker: kicker,
                             title: label,
                             titlePlaceholder: "Name this key",
                             subtitle: pendingFingerprint ?? editing?.fingerprint ?? waiting,
                             badge: type?.displayName,
                             badgeTint: .info,
                             facts: [HostsController.biometryPhrase(CredentialVaultKeyStore.biometryAvailable,
                                                                    capitalized: true), hosts]))
    }

    /// What Save Key is waiting for, on each way in.
    static func waitingWords(for path: KeyPathChoices.Path) -> String {
        switch path {
        case .generate: return "Generate a key to save it."
        case .importKey: return "Verify the key to save it."
        case .existing: return "Pick a key pair and use it to save it."
        }
    }

    /// The footer's line: what Save is waiting for, or what Return does.
    private func refreshFooterHint() {
        let text: String
        if workInFlight > 0 {
            text = "Working on the key\u{2026}"
        } else if editing == nil && pendingPrivateKey == nil {
            text = Self.waitingWords(for: mode)
        } else if presentation == .sheet {
            text = editing == nil ? "Ready. Return saves \u{00B7} Esc cancels" : "Return saves \u{00B7} Esc cancels"
        } else if isDirty || editing == nil {
            text = "Return saves \u{00B7} Esc cancels"
        } else {
            text = ""
        }
        guard presentation == .panel else {
            sheetFooterHint?.stringValue = text
            return
        }
        footerHint.preferredMaxLayoutWidth = Self.panelContentWidth
        footerHint.stringValue = text
        footerHint.isHidden = text.isEmpty
        footerHint.textColor = HelmTheme.mutedInk(ThemeManager.shared.theme)
    }

    /// The name is missing: say so beside the field, not with a beep.
    private func flagName() {
        labelField.showsIssue = true
        setStatusTone(.critical)
        statusLabel.stringValue = "Name the key first. The name goes into the key\u{2019}s comment."
        view.window?.makeFirstResponder(labelField)
    }

    #if FM_SELFTESTS
    /// K2: what the create form is showing, read off the real switches.
    var debugMode: String { mode.rawValue }
    var debugChoices: KeyPathChoices { choices }
    var debugExistingPicker: HostKeyPicker { existingPicker }
    var debugExistingEmptyText: String? { existingEmptyLabel.isHidden ? nil : existingEmptyLabel.stringValue }
    var debugPreview: RecordPreviewHeader { preview }
    var debugFooterHint: String? {
        guard presentation == .panel else { return sheetFooterHint?.stringValue }
        return footerHint.isHidden ? nil : footerHint.stringValue
    }
    var debugPublicKeyView: HelmTextView { publicKeyView }
    var debugKeyForm: HelmFormSheet { form }
    var debugType: String { typeSwitch.selected }
    /// The sheet's way in, picked through its real switch.
    func debugSetMode(_ path: KeyPathChoices.Path) { modeSwitch.debugClickTab(id: path.rawValue) }
    var debugModeSwitch: HelmSegmentedTabs { modeSwitch }
    var debugDropZone: KeyDropZone { importDropZone }
    /// "Add a certificate", through the disclosure button itself.
    func debugShowCertificate() { certificateDisclosure.performClick(nil) }
    var debugCertificateShowing: Bool { certificateFieldRow?.isHidden == false }
    var debugSaveButton: HelmButton { saveButton }
    /// The sheet's two cards, in the sheet's coordinates.
    var debugCardFrames: [NSRect] {
        (sheetRow?.subviews ?? []).map { $0.convert($0.bounds, to: view) }
    }
    /// The ways' shared box, and each way's own height.
    var debugWaysBoxHeight: CGFloat { waysBox?.frame.height ?? 0 }
    var debugGenerateHeight: CGFloat { generatePanel.fittingSize.height }
    var debugImportHeight: CGFloat { importPanel.fittingSize.height }
    /// Whether the cards are taller than the room the scroll view has.
    var debugBodyScrolls: Bool {
        guard let scroll = sheetRow?.enclosingScrollView, let document = scroll.documentView else { return false }
        return document.frame.height > scroll.contentView.bounds.height + 0.5
    }
    var debugCardKickers: [String] {
        (sheetRow?.subviews ?? []).compactMap { ($0 as? KeySheetColumn)?.debugKicker }
    }
    #endif

    @objc private func copyPublicKey() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(publicKeyView.string, forType: .string)
    }

    @objc private func copyFingerprint() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(fingerprintField.stringValue, forType: .string)
    }

    // MARK: Save / Delete / Cancel

    private func updateSaveEnabled() {
        saveButton?.isEnabled = editing != nil || pendingPrivateKey != nil
        refreshFooterHint()
    }

    @objc private func save() {
        let label = labelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { flagName(); return }

        if let editing {
            var key = editing
            key.label = label
            let cert = certificateView.string.trimmingCharacters(in: .whitespacesAndNewlines)
            key.certificate = cert.isEmpty ? nil : cert
            let newPassphrase = passphraseField.stringValue.isEmpty ? nil : passphraseField.stringValue
            if newPassphrase != nil { key.hasPassphrase = true }
            onUpdate?(key, newPassphrase)
        } else {
            guard let privateKey = pendingPrivateKey, let publicKey = pendingPublicKeyLine, let fingerprint = pendingFingerprint else {
                return
            }
            let cert = certificateView.string.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = SSHKey(
                label: label,
                type: pendingType,
                publicKey: publicKey,
                fingerprint: fingerprint,
                certificate: cert.isEmpty ? nil : cert,
                hasPassphrase: pendingPassphrase != nil
            )
            onSave?(key, privateKey, pendingPassphrase)
        }
        finishSave()
    }

    /// A sheet dismisses; a panel stays and the page re-reads the key.
    private func finishSave() {
        guard presentation == .panel else { dismiss(self); return }
        isDirty = false
        refreshPanelFooter()
        onDirtyChange?(false)
    }

    // MARK: The panel (K6, K7, K8)

    static let panelContentWidth: CGFloat = WorkspaceInspectorController.width - 2 * HelmFormSheet.panelGutter

    private let panelFooter = NSStackView()
    private lazy var panelCopyButton = HelmButton(title: "Copy Public Key", variant: .primary, symbol: "doc.on.doc",
                                                  target: self, action: #selector(copyPublicKey))
    private lazy var panelMenuButton: HelmButton = {
        let b = HelmButton(symbol: "ellipsis", variant: .secondary, target: self, action: #selector(panelMenuClicked(_:)))
        b.toolTip = "More actions"
        b.setAccessibilityLabel("More actions")
        return b
    }()
    private lazy var panelCancelButton = HelmButton(title: "Cancel", variant: .secondary,
                                                    target: self, action: #selector(panelCancelClicked))
    private lazy var panelSaveButton = HelmButton(title: "Save Key", variant: .primary,
                                                  target: self, action: #selector(panelSaveClicked))
    private var hostLinks: [HelmButton] = []

    /// K6: each host using this key, a link that jumps to it.
    private func buildHostLinks() {
        form.addSection("Hosts using it", number: "04")
        let links = NSStackView()
        links.orientation = .vertical
        links.alignment = .leading
        links.spacing = HelmMetrics.s0
        for (index, host) in panelHosts.enumerated() {
            let link = HelmButton(title: host.label, variant: .quiet, size: .small, symbol: "server.rack",
                                  target: self, action: #selector(hostLinkClicked(_:)))
            link.tag = index
            link.toolTip = "Show \(host.label)"
            link.setAccessibilityLabel("Show host \(host.label)")
            hostLinks.append(link)
            links.addArrangedSubview(link)
        }
        form.addRow(links)
    }

    @objc private func hostLinkClicked(_ sender: NSButton) {
        guard sender.tag < panelHosts.count else { return }
        onOpenHost?(panelHosts[sender.tag].id)
    }

    /// C1: Copy Public Key (and a menu) while nothing changed; Cancel and
    /// Save Key once something has, and always for a new key.
    func refreshPanelFooter() {
        guard presentation == .panel else { return }
        refreshFooterHint()
        panelFooter.arrangedSubviews.forEach { panelFooter.removeArrangedSubview($0); $0.removeFromSuperview() }
        panelFooter.orientation = .horizontal
        panelFooter.alignment = .centerY
        panelFooter.spacing = HelmMetrics.s2
        if isDirty || editing == nil {
            panelFooter.distribution = .fillEqually
            panelFooter.addArrangedSubview(panelCancelButton)
            panelFooter.addArrangedSubview(panelSaveButton)
        } else {
            panelFooter.distribution = .fill
            panelFooter.addArrangedSubview(panelCopyButton)
            panelCopyButton.setContentHuggingPriority(.defaultLow, for: .horizontal)
            if !panelMenu.isEmpty {
                panelFooter.addArrangedSubview(panelMenuButton)
                panelMenuButton.setContentHuggingPriority(.required, for: .horizontal)
            }
        }
    }

    /// Re-decide whether the form differs from what it opened with.
    private func fieldsChanged() {
        if !labelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { labelField.showsIssue = false }
        refreshPreview()
        guard presentation == .panel else { return }
        let label = labelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let cert = certificateView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let dirty: Bool
        if let editing {
            dirty = label != editing.label || cert != (editing.certificate ?? "") || !passphraseField.stringValue.isEmpty
        } else {
            dirty = !label.isEmpty || pendingPrivateKey != nil || !cert.isEmpty
        }
        guard dirty != isDirty else { return }
        isDirty = dirty
        refreshPanelFooter()
        onDirtyChange?(dirty)
    }

    func controlTextDidChange(_ obj: Notification) { fieldsChanged() }

    @objc private func certificateChanged() { fieldsChanged() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard presentation == .panel else { return false }
        if commandSelector == #selector(NSResponder.insertNewline(_:)), isDirty || editing == nil {
            savePanel()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)), isDirty || editing == nil {
            cancelPanel()
            return true
        }
        return false
    }

    /// Save from the panel. Returns whether it saved: a new key needs a
    /// generated or verified key first, and every key a label.
    @discardableResult
    func savePanel() -> Bool {
        let label = labelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { flagName(); return false }
        guard editing != nil || pendingPrivateKey != nil else {
            setStatusTone(.critical)
            statusLabel.stringValue = "Generate, import or paste a key before saving."
            return false
        }
        save()
        return true
    }

    func cancelPanel() { onPanelCancel?() }

    @objc private func panelCancelClicked() { cancelPanel() }
    @objc private func panelSaveClicked() { savePanel() }

    @objc private func panelMenuClicked(_ sender: NSButton) {
        makePanelMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + HelmMetrics.s1), in: sender)
    }

    private func makePanelMenu() -> NSMenu {
        let menu = NSMenu()
        for (index, action) in panelMenu.enumerated() {
            let item = NSMenuItem(title: action.title, action: #selector(panelMenuItemPicked(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            if let symbol = action.symbol { item.image = HelmSymbol.image(symbol, pointSize: HelmType.scaled(12)) }
            menu.addItem(item)
        }
        return menu
    }

    @objc private func panelMenuItemPicked(_ sender: NSMenuItem) {
        guard sender.tag < panelMenu.count else { return }
        panelMenu[sender.tag].run()
    }

    /// The key the form is for, or `nil` for a new key.
    var currentRecord: SSHKey? { editing }

    /// A preset's first step, in the panel: Import Key File opens the file
    /// chooser. A sheet does this from `viewDidAppear`, so this does nothing
    /// for one: `presentKeySheet` calls both, and a sheet answering here too
    /// queued a second chooser behind the first.
    func beginPreset() {
        guard presentation == .panel else { return }
        if preset == .importFile { chooseImportFile() }
    }

    func focusFirstField() {
        switch preset {
        case .paste?: view.window?.makeFirstResponder(importTextView.textView)
        case .certificate?: view.window?.makeFirstResponder(certificateView.textView)
        default: view.window?.makeFirstResponder(labelField)
        }
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    #if FM_SELFTESTS
    var debugIsDirty: Bool { isDirty }
    var debugFooterTitles: [String] {
        panelFooter.arrangedSubviews.compactMap { ($0 as? HelmButton).map { $0.title.isEmpty ? ($0.accessibilityLabel() ?? "") : $0.title } }
    }
    var debugFooterButtons: [HelmButton] { panelFooter.arrangedSubviews.compactMap { $0 as? HelmButton } }
    var debugLabelField: HelmTextField { labelField }
    var debugCertificateView: HelmTextView { certificateView }
    var debugPublicKey: String { publicKeyView.string }
    var debugFingerprint: String { fingerprintField.stringValue }
    var debugHostLinks: [HelmButton] { hostLinks }
    var debugStatus: String { statusLabel.stringValue }
    var debugPanelMenuTitles: [String] { makePanelMenu().items.map(\.title) }
    func debugType(_ text: String, into field: NSTextField) {
        field.stringValue = text
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
    }
    @discardableResult
    func debugCommand(_ selector: Selector, in field: NSTextField) -> Bool {
        guard let editor = field.window?.fieldEditor(true, for: field) as? NSTextView else { return false }
        return control(field, textView: editor, doCommandBy: selector)
    }
    /// Stand in for a generate or verify that succeeded, with fixture bytes
    /// that never reach the Keychain from a suite.
    func debugSetPendingKey(publicKey: String, fingerprint: String) {
        pendingPrivateKey = Data("fixture".utf8)
        pendingPublicKeyLine = publicKey
        pendingFingerprint = fingerprint
        publicKeyView.string = publicKey
        fingerprintField.stringValue = fingerprint
        updateSaveEnabled()
        fieldsChanged()
    }
    #endif

    @objc private func deleteKey() {
        guard let id = editing?.id else { return }
        onDelete?(id)
        dismiss(self)
    }

    @objc private func cancel() {
        onCancel?()
        guard presentation == .sheet else { cancelPanel(); return }
        dismiss(self)
    }

    // MARK: Small view helpers

    /// The status line's hue, re-derived from the *active* theme rather than
    /// pinned to `.systemRed`/`.systemGreen`. Routed through `HelmContrast`
    /// because a `HelmTint` hue is safe as a fill and is not automatically
    /// safe as text (Phase 0's rule, audit §5.7) - the sheet's own background
    /// is what it has to clear here.
    private func setStatusTone(_ tint: HelmTint) {
        statusTone = tint
        applyStatusTone(ThemeManager.shared.theme)
    }

    private func applyStatusTone(_ theme: HelmTheme) {
        statusLabel.textColor = HelmContrast.legibleTintedText(tintHex: statusTone.hex(in: theme),
                                                               over: HelmTheme.nsColor(theme.chromeBackgroundHex),
                                                               theme: theme)
    }
}

// MARK: - Drag-and-drop import zone

/// A dashed drop target for a private key file, which also opens the file
/// chooser when clicked (Option A of the New Key dialog study: one place for
/// a file, dropped or chosen, where there used to be a drop zone and a file
/// button beside it). It is a `HoverHighlightView`, so the click arrives
/// through a real recognizer and the zone has a role, a label, a focus ring
/// and a keyboard press (GL-16).
final class KeyDropZone: HoverHighlightView {
    var onDropFile: ((URL) -> Void)?
    /// A click, or a press from the keyboard or VoiceOver.
    var onChoose: (() -> Void)?

    static let minimumHeight: CGFloat = 56
    private let glyph = NSImageView()
    private let label = NSTextField(wrappingLabelWithString: "")
    private static let iconSide: CGFloat = 16
    private static let inset: CGFloat = HelmMetrics.s3

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        registerForDraggedTypes([.fileURL])
        wantsLayer = true
        layer?.borderWidth = 1.5
        cornerRadius = 8
        glyph.image = NSImage(systemSymbolName: "tray.and.arrow.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: HelmType.scaled(13), weight: .medium))
        glyph.translatesAutoresizingMaskIntoConstraints = false
        glyph.setContentHuggingPriority(.required, for: .horizontal)
        glyph.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.font = HelmType.caption()
        label.maximumNumberOfLines = 2
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let line = NSStackView(views: [glyph, label])
        line.orientation = .horizontal
        line.alignment = .centerY
        line.spacing = HelmMetrics.s2
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            glyph.widthAnchor.constraint(equalToConstant: Self.iconSide),
            line.centerXAnchor.constraint(equalTo: centerXAnchor),
            line.centerYAnchor.constraint(equalTo: centerYAnchor),
            line.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Self.inset),
            line.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.inset),
            line.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: HelmMetrics.s2),
            line.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -HelmMetrics.s2),
            heightAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumHeight),
        ])
        // As short as the text allows, never under the minimum.
        let hug = heightAnchor.constraint(equalToConstant: Self.minimumHeight)
        hug.priority = .defaultLow
        hug.isActive = true
        accessibilityRoleOverride = .button
        accessibilityLabelOverride = "Choose a private key file"
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(clicked)))
        applyTheme(ThemeManager.shared.theme)
    }

    /// The drop zone's dashed-looking border used to be
    /// `NSColor.tertiaryLabelColor`, a fixed system grey that knows nothing
    /// about the active palette (audit §5.3). It takes the raised well's
    /// fill and edge, and "Choose File" the accent, made legible on that
    /// fill rather than trusted to be (a `HelmTint` hue is not text-safe).
    func applyTheme(_ theme: HelmTheme) {
        let fill = HelmField.fill(theme, surface: .raised)
        normalColor = fill
        hoverColor = fill.hoverShifted(by: 0.06, forMode: theme.mode)
        layer?.borderColor = HelmField.border(theme, surface: .raised).cgColor
        let muted = HelmField.mutedInk(theme, surface: .raised)
        glyph.contentTintColor = muted
        let link = HelmContrast.legibleTintedText(tintHex: theme.accentHex, over: fill, theme: theme)
        let text = NSMutableAttributedString(string: "Drop a private key file here, or ",
                                             attributes: [.font: HelmType.caption(), .foregroundColor: muted])
        text.append(NSAttributedString(string: "Choose File\u{2026}",
                                       attributes: [.font: NSFont.systemFont(ofSize: HelmType.scaled(12), weight: .semibold),
                                                    .foregroundColor: link]))
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        text.addAttribute(.paragraphStyle, value: centred, range: NSRange(location: 0, length: text.length))
        label.attributedStringValue = text
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The label wraps against the zone's own width less the icon and the
    /// insets, never against its own (gotcha (22)).
    override func layout() {
        super.layout()
        let width = max(80, (bounds.width - 2 * Self.inset - Self.iconSide - HelmMetrics.s2).rounded(.down))
        guard abs(label.preferredMaxLayoutWidth - width) > 0.5 else { return }
        label.preferredMaxLayoutWidth = width
        label.invalidateIntrinsicContentSize()
    }

    @objc private func clicked() { onChoose?() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: nil) ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
              let url = urls.first else { return false }
        onDropFile?(url)
        return true
    }

    #if FM_SELFTESTS
    var debugText: String { label.stringValue }
    #endif
}

/// The key form's status line, which takes no room while it says nothing - an
/// empty wrapping label in the Details card left a blank band under Generate.
final class KeyStatusLabel: NSTextField {
    override var stringValue: String {
        didSet { isHidden = stringValue.isEmpty }
    }
}
