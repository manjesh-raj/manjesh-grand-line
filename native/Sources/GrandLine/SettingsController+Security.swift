// Grand Line - native macOS app.
//
// FR5-P-06 of full review 5 (GL-36), part of `SettingsController`'s
// decomposition by page: the Security page: its rows, Power, Xcode, the lock
// thresholds, and (fm/grandline-google-signin-lock) the Google client and
// the pinned account the app lock signs in with.
//
// Split out verbatim along the controller's own `// MARK:` seams. No statement
// changed in the move; `private` was dropped where the family reaches a member
// across files, and a stored property moved to the main file, because an
// extension cannot hold one. The same as `HomeCanvasController`'s split. See
// `SettingsController.swift`'s header.

import AppKit

extension SettingsController {

    // MARK: - Security

    func buildSecuritySections() -> [SettingsSection] {
        securityStackHost.orientation = .vertical
        securityStackHost.alignment = .leading
        securityStackHost.spacing = 0
        securityStackHost.translatesAutoresizingMaskIntoConstraints = false

        let (idle, session) = AppLockController.configuredThresholds()
        appLockSwitch.onToggle = { [weak self] in self?.appLockToggled() }
        appLockSwitch.isOn = AppSettings.shared.appLockEnabled != false
        appLockSwitch.setAccessibilityLabel("Require a password to open Grand Line")
        // The password lock's row, unchanged but for its last sentence, which
        // points at the Google option below (`fm/grandline-google-signin-lock`).
        let passwordRow = SettingsRow(title: "Require a password to open Grand Line",
                                      description: Self.passwordLockDescription(googleOn: GoogleSignInSetup.usesGoogle),
                                      control: appLockSwitch)
        appLockRow = passwordRow

        googleSignInSwitch.onToggle = { [weak self] in self?.googleSignInToggled() }
        googleSignInSwitch.setAccessibilityLabel("Require Google sign-in to open Grand Line")
        let googleRow = SettingsRow(title: "Require Google sign-in to open Grand Line",
                                    description: Self.googleSignInDescription(pinned: GoogleSignInSetup.isPinned),
                                    control: googleSignInSwitch)
        googleSignInRow = googleRow

        // The client ID is an ordinary setting; the secret goes to the
        // Keychain and is never read back into this page (GL-25: a read can
        // prompt). Both commit on Return and on focus loss (gotcha (19)).
        configure(googleClientIDField)
        googleClientIDField.setAccessibilityLabel("Google client ID")
        let clientIDPreferred = googleClientIDField.widthAnchor.constraint(equalToConstant: 240)
        clientIDPreferred.priority = NSLayoutConstraint.Priority(260)
        clientIDPreferred.isActive = true
        googleClientIDField.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true

        configure(googleSecretField)
        googleSecretField.setAccessibilityLabel("Google client secret")
        let secretPreferred = googleSecretField.widthAnchor.constraint(equalToConstant: 170)
        secretPreferred.priority = NSLayoutConstraint.Priority(260)
        secretPreferred.isActive = true
        googleSecretChip.font = HelmType.caption()
        googleSecretChip.setContentHuggingPriority(.required, for: .horizontal)
        googleSecretChip.setContentCompressionResistancePriority(.required, for: .horizontal)
        let secretControls = NSStackView(views: [googleSecretField, googleSecretChip])
        secretControls.orientation = .horizontal
        secretControls.spacing = HelmMetrics.s2
        secretControls.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true

        pinnedAccountLabel.font = HelmType.body()
        pinnedAccountLabel.lineBreakMode = .byTruncatingMiddle
        pinnedAccountLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pinButton.target = self
        pinButton.action = #selector(pinWithGoogleTapped)
        let accountControls = NSStackView(views: [pinnedAccountLabel, pinButton])
        accountControls.orientation = .horizontal
        accountControls.spacing = HelmMetrics.s2
        accountControls.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true
        let accountRow = SettingsRow(title: "Pinned account",
                                     description: Self.pinnedAccountDescription(hasClient: true),
                                     control: accountControls)

        let idleRow = SettingsRow(title: "Lock when idle",
                                  description: Self.thresholdDescription(
                                      "The lock screen appears after this long with no keyboard or mouse anywhere on the Mac.",
                                      overrideKey: AppLockController.idleOverrideKey),
                                  control: configureThresholdPopUp(lockIdlePopUp, choices: AppLockController.idleChoices,
                                                                   value: idle, overrideKey: AppLockController.idleOverrideKey,
                                                                   label: "Lock when idle"))
        let sessionRow = SettingsRow(title: "Lock after a full session",
                                     description: Self.thresholdDescription(
                                         "A hard ceiling, counted from the last unlock, regardless of activity.",
                                         overrideKey: AppLockController.sessionOverrideKey),
                                     control: configureThresholdPopUp(lockSessionPopUp, choices: AppLockController.sessionChoices,
                                                                      value: session, overrideKey: AppLockController.sessionOverrideKey,
                                                                      label: "Lock after a full session"))
        // The two switches and the thresholds are the lock; the client and
        // the pin are Google's setup, in a section of their own under the
        // card, where their long lines have the page's full width.
        let lockRows = [passwordRow, googleRow, idleRow, sessionRow]
        let googleSetupRows = [
            SettingsRow(title: "Google client ID",
                        description: "From your Google Cloud project\u{2019}s Desktop OAuth client, kept in Grand Line\u{2019}s settings.",
                        control: googleClientIDField),
            SettingsRow(title: "Client secret",
                        description: "Kept in the Keychain, never in a file.",
                        control: secretControls),
            accountRow,
        ]
        refreshGoogleSignInRows()

        // The vault's own settings (auto-lock, clipboard clear, Touch ID
        // unlock) are sealed **inside** the encrypted vault file, so this
        // page genuinely cannot read them without unlocking it - and
        // AGENTS.md is explicit that anything reaching the vault from outside
        // the vault page goes through the vault's own unlock. So this row
        // states what is true from here and sends the captain to the one
        // place that can change it, rather than drawing controls that would
        // need a Touch ID prompt to populate.
        let openVault = HelmButton(title: "Open \(PlaceName.of(.poneglyph))", variant: .secondary,
                                   target: self, action: #selector(openVault))
        let vaultRows = [
            SettingsRow(title: "Vault settings live in the vault",
                        description: "Auto-lock, clipboard clearing and Touch ID are changed in \(PlaceName.of(.poneglyph)) once it is unlocked.",
                        more: "They are stored encrypted inside the vault itself, so they can\u{2019}t be changed from here.",
                        control: openVault),
        ]
        // Set-2: the lock and the vault's pointer are the split card's.
        splitPlans[.security] = SplitPlan(rows: lockRows + vaultRows)

        let lockSection = SettingsSection(heading: "App lock", group: SettingsGroup(rows: lockRows),
                                          foot: Self.appLockFoot)
        // What the lock does not protect stays in sight (FA-S-01), not
        // behind the password row's More.
        lockSection.footStaysInSight = true
        return [
            lockSection,
            SettingsSection(heading: "Google sign-in", group: SettingsGroup(rows: googleSetupRows),
                            foot: Self.googleSetupFoot),
            SettingsSection(heading: "Poneglyph vault", group: SettingsGroup(rows: vaultRows)),
            // F-04: what Spotlight may index and show.
            buildSpotlightSection(),
            // FR5-S-04: whether saving a link loads its page.
            buildReadingListSection(),
            // Vegapunk, Phase 1: whether a card may answer a captain call.
            buildVegapunkSection(),
            SettingsSection(heading: "System", group: SettingsGroup(custom: securityStackHost,
                                                                    insets: NSEdgeInsets())),
            SettingsSection(heading: "Power", group: SettingsGroup(rows: [buildLidClosedRow()]),
                            foot: "This is a macOS setting (pmset disablesleep), not a Grand Line one. Changing it asks for an administrator through macOS's own prompt - Grand Line never sees your password."),
            SettingsSection(heading: "Xcode", group: SettingsGroup(rows: [buildMetalToolchainRow()]),
                            foot: Self.metalToolchainFoot),
        ]
    }

    // MARK: - Reading list (FR5-S-04)

    static let readerKeepsTextTitle = "Keep article text when a link is saved"
    static let readerKeepsTextHelp = "Keeps each saved page\u{2019}s text on this Mac, so reader mode opens it at once."
    static let readerKeepsTextMore = "On, Grand Line loads each saved page once, off screen, with no sound or pop-ups. "
        + "Off, only the link is saved, and the page loads when you open it."

    func buildReadingListSection() -> SettingsSection {
        let toggle = HelmToggle()
        toggle.isOn = AppSettings.shared.readerKeepsArticleText
        toggle.setAccessibilityLabel(Self.readerKeepsTextTitle)
        toggle.onToggle = { [weak toggle] in
            AppSettings.shared.readerKeepsArticleText = toggle?.isOn ?? true
        }
        readerKeepsTextToggle = toggle
        return SettingsSection(heading: "Reading list",
                               group: SettingsGroup(rows: [SettingsRow(title: Self.readerKeepsTextTitle,
                                                                       description: Self.readerKeepsTextHelp,
                                                                       more: Self.readerKeepsTextMore,
                                                                       control: toggle)]),
                               foot: "Links saved from the Services menu, the capture panel or a Shortcut are fetched without being opened, so this decides whether that happens.")
    }

    // MARK: - Vegapunk (Phase 1)

    static let vegapunkAnswerHelp = "Lets a held call\u{2019}s card in \(PlaceName.of(.vegapunk)) answer it or put "
        + "it aside."
    static let vegapunkAnswerMore = "The card shows the exact command before you press, and nothing runs while Grand "
        + "Line is locked. Off, cards still keep your picks and words as a draft."

    // Vegapunk, Phase 3: the message box's microphone has no setting of its
    // own. It follows the Dictation page, so this row says so and opens it.
    static func vegapunkDictationHelp(key: String) -> String {
        let parts = [
            "The microphone in \(PlaceName.of(.vegapunk))\u{2019}s message box uses the engine the Dictation page is set to:",
            "Apple Speech, or local Whisper when it is on there.",
            "While the box has the keyboard, a tap of \(key) starts and stops it.",
            "The words go into the box for you to read before you send, and nothing is pasted anywhere.",
        ]
        return parts.joined(separator: " ")
    }

    func buildVegapunkSection() -> SettingsSection {
        let toggle = HelmToggle()
        toggle.isOn = AppSettings.shared.vegapunkAnswersCalls
        toggle.setAccessibilityLabel(VegapunkActions.settingTitle)
        toggle.onToggle = { [weak toggle] in
            AppSettings.shared.vegapunkAnswersCalls = toggle?.isOn ?? false
        }
        vegapunkAnswerToggle = toggle
        let openDictation = HelmButton(title: "Open \(PlaceName.of(.dictation))", variant: .secondary,
                                       target: self, action: #selector(openDictationPage))
        let key = AppSettings.shared.dictationShortcut.displayString
        let rows = [
            SettingsRow(title: "Let Vegapunk answer captain calls", description: Self.vegapunkAnswerHelp,
                        more: Self.vegapunkAnswerMore, control: toggle),
            SettingsRow(title: "Dictation in the message box",
                        description: "Talk into \(PlaceName.of(.vegapunk))\u{2019}s message box with a tap of \(key).",
                        more: Self.vegapunkDictationHelp(key: key), control: openDictation),
        ]
        return SettingsSection(heading: "Vegapunk", group: SettingsGroup(rows: rows),
                               foot: "Off until you turn it on. What a card sends is recorded in firstmate\u{2019}s backlog, where your first mate reads it.")
    }

    @objc private func openDictationPage() {
        onNavigate?(.dictation)
    }

    // MARK: - Power (lid closed)

    static let lidClosedHelp = "Keeps this Mac awake with the lid closed, so agents keep running."
    static let lidClosedMore = "It turns off all sleep, with the lid open or closed and on battery as well as on power. A closed Mac in a bag gets hot and drains its battery quickly, so turn this off when you no longer need it."

    /// Every time the Security page comes on screen, not once: both the lid
    /// setting and the Metal Toolchain are the system's, they outlive this
    /// app, and they can change from a terminal behind the page's back.
    func refreshSystemStateIfShown() {
        guard selectedCategory == .security else { return }
        lidKeepAwake.refresh()
        metalToolchain.refresh()
    }

    private func buildLidClosedRow() -> SettingsRow {
        lidClosedSwitch.setAccessibilityLabel("Never sleep, even with the lid closed")
        lidClosedSwitch.onToggle = { [weak self] in
            guard let self else { return }
            self.lidKeepAwake.requestChange(to: self.lidClosedSwitch.isOn)
        }
        lidClosedStatusLabel.font = HelmType.caption()
        lidClosedStatusLabel.textColor = HelmTheme.mutedInk(theme)
        let trailing = NSStackView(views: [lidClosedStatusLabel, lidClosedPill, lidClosedSwitch])
        trailing.orientation = .horizontal
        trailing.alignment = .centerY
        trailing.spacing = HelmMetrics.s2
        let row = SettingsRow(title: "Never sleep, even with the lid closed",
                              description: Self.lidClosedHelp, more: Self.lidClosedMore, control: trailing)
        lidClosedRow = row
        lidKeepAwake.onChange = { [weak self] in self?.renderLidClosedRow() }
        renderLidClosedRow()
        return row
    }

    /// Paints the row from the model, and only from the model - the switch
    /// is set here after every click, which is what snaps it back to the
    /// real state while the prompt is up or after a cancel.
    private func renderLidClosedRow() {
        let state = lidKeepAwake.state
        let changing = lidKeepAwake.isChanging
        lidClosedSwitch.isOn = state.isOn
        var known = false
        if case .known = state { known = true }
        lidClosedSwitch.isEnabled = known && !changing

        let status: String?
        switch state {
        case _ where changing: status = "Waiting for approval\u{2026}"
        case .checking: status = "Checking\u{2026}"
        case .unknown: status = "Unknown"
        case .known: status = nil
        }
        lidClosedStatusLabel.stringValue = status ?? ""
        lidClosedStatusLabel.isHidden = status == nil
        // A non-default, system-wide state, so a capsule rather than a dot
        // and a word, and a warning tint because of the heat and the battery.
        lidClosedPill.configure(text: "On", tint: .warn, theme: theme)
        lidClosedPill.isHidden = !state.isOn || changing

        var description = Self.lidClosedHelp
        switch state {
        case .known(true):
            description += " On now - it stays on, even after Grand Line quits, until you turn it off here."
        case .unknown(let reason):
            description += " Could not read the current setting - \(reason)."
        case .known(false), .checking:
            break
        }
        if let message = lidKeepAwake.message { description += " " + message }
        lidClosedRow?.descriptionLabel?.stringValue = description
        // The status text beside the switch comes and goes, which moves the
        // control column - and the page only re-wraps on a *page* width
        // change. Without this, "Waiting for approval" clips the description
        // to the line count it had before (gotcha (22)). Security is never
        // the wide page, so the section width is the page width.
        if lastPageWidth > 0 { lidClosedRow?.relayoutDescription(cardWidth: lastPageWidth) }
    }

    // MARK: - Xcode (Metal Toolchain)

    static let metalToolchainHelp = "Xcode\u{2019}s compiler for Metal shaders, which Grand Line\u{2019}s release build needs."
    static let metalToolchainMore = "Since Xcode 26 it is a separate download rather than part of Xcode. Without it, "
        + "build_native_app.sh fails."

    static let metalToolchainFoot = "This is an Xcode component, not a Grand Line setting, and every project on this Mac shares it. The switch runs Xcode's own xcodebuild -downloadComponent and -deleteComponent, the same as Xcode > Settings > Components. Neither asks for a password."

    private func buildMetalToolchainRow() -> SettingsRow {
        metalToolchainSwitch.setAccessibilityLabel("Metal Toolchain")
        metalToolchainSwitch.onToggle = { [weak self] in self?.metalToolchainToggled() }
        metalToolchainStatusLabel.font = HelmType.caption()
        metalToolchainStatusLabel.textColor = HelmTheme.mutedInk(theme)
        let trailing = NSStackView(views: [metalToolchainStatusLabel, metalToolchainSwitch])
        trailing.orientation = .horizontal
        trailing.alignment = .centerY
        trailing.spacing = HelmMetrics.s2
        let row = SettingsRow(title: "Metal Toolchain", description: Self.metalToolchainHelp,
                              more: Self.metalToolchainMore, control: trailing)
        metalToolchainRow = row
        metalToolchain.onChange = { [weak self] in self?.renderMetalToolchainRow() }
        renderMetalToolchainRow()
        return row
    }

    /// Turning it on is a download the captain can repeat at no cost. Turning
    /// it off deletes it and breaks the next release build, and nothing from
    /// macOS asks first - unlike the lid switch, whose administrator prompt
    /// is its own confirmation - so this page asks.
    private func metalToolchainToggled() {
        let wantOn = metalToolchainSwitch.isOn
        if !wantOn, metalToolchain.state.isOn, !metalToolchain.isChanging {
            let confirmed = HelmConfirm.confirm(
                title: "Remove the Metal Toolchain?",
                body: "Xcode deletes its copy of the Metal shader compiler. Grand Line's release build, and any other project with Metal shaders, fails until you turn this back on and it downloads again.",
                confirmTitle: "Remove", destructive: true, symbol: "hammer", hue: .amber)
            guard confirmed else {
                renderMetalToolchainRow()
                return
            }
        }
        metalToolchain.requestChange(to: wantOn)
    }

    /// Paints the row from the model and only from the model, so the switch
    /// snaps back to the real state after every click until a re-read moves it.
    private func renderMetalToolchainRow() {
        let state = metalToolchain.state
        metalToolchainSwitch.isOn = state.isOn
        metalToolchainSwitch.isEnabled = state.isKnown && !metalToolchain.isChanging

        let status: String?
        switch (metalToolchain.change, state) {
        case (.installing?, _): status = metalToolchain.progress ?? "Starting download\u{2026}"
        case (.removing?, _): status = "Removing\u{2026}"
        case (nil, .checking): status = "Checking\u{2026}"
        case (nil, .unavailable): status = "Needs Xcode"
        case (nil, .unknown): status = "Unknown"
        case (nil, .known): status = nil
        }
        metalToolchainStatusLabel.stringValue = status ?? ""
        metalToolchainStatusLabel.isHidden = status == nil

        var description = Self.metalToolchainHelp
        switch state {
        case _ where metalToolchain.change == .installing:
            description += " Downloading from Apple now. It can take several minutes, and it carries on if you leave this page."
        case .known(true, let build):
            description += build.map { " Installed now (build \($0))." } ?? " Installed now."
        case .known(false, _):
            description += " Not installed now. Turn it on to download it."
        case .unavailable(let reason):
            description += " Unavailable on this Mac - \(reason)."
        case .unknown(let reason):
            description += " Could not read the current state - \(reason)."
        case .checking:
            break
        }
        if let message = metalToolchain.message { description += " " + message }
        metalToolchainRow?.descriptionLabel?.stringValue = description
        // The status text beside the switch comes, goes and changes width as
        // the download reports progress, which moves the control column - and
        // the page only re-wraps on a page width change (gotcha (22)).
        if lastPageWidth > 0 { metalToolchainRow?.relayoutDescription(cardWidth: lastPageWidth) }
    }

    /// Rebuilt (not only re-themed) on every status change, since the
    /// trailing control differs by status - a pill, a button, or plain text.
    func rebuildSecuritySection() {
        for view in securityStackHost.arrangedSubviews {
            securityStackHost.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let row = sudoTouchIDRow()
        securityStackHost.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: securityStackHost.widthAnchor).isActive = true
        sudoRowHost = row
        refreshSplitCard(.security)
        applyTheme()
    }

    private func sudoTouchIDRow() -> SettingsRow {
        var desc = "Use your fingerprint instead of typing your password at a terminal prompt."
        let statusView: NSView
        switch sudoTouchIDStatus {
        case .checking:
            statusView = rowLabel("Checking\u{2026}")
        case .enabled:
            // The one enabled state with an action: the `pam_tid.so` line is
            // in a real `/etc/pam.d/sudo_local` this app can edit. The pill
            // stays - it states what is true - and the button sits beside it.
            let disable = HelmButton(title: isDisablingSudo ? "Disabling\u{2026}" : "Disable",
                                     variant: .secondary, target: self,
                                     action: #selector(disableSudoTouchIDClicked))
            disable.isEnabled = !isDisablingSudo
            disable.toolTip = "Remove the Touch ID line from /etc/pam.d/sudo_local (asks for your password)"
            let pair = NSStackView(views: [pillView(text: "On", tint: .good, style: .dotWord), disable])
            pair.orientation = .horizontal
            pair.alignment = .centerY
            pair.spacing = HelmMetrics.s2
            statusView = pair
        case .enabledNixDarwin:
            // Enabled, and the same symlink-into-the-store wall the
            // not-enabled nix-darwin case hits - so the same answer, pointed
            // the other way. Deliberately no Disable button: the store is
            // read-only, and an edit that did land would be regenerated away
            // by the next rebuild.
            desc += " It is on, but this Mac is managed by nix-darwin, where /etc/pam.d/sudo_local is regenerated from your flake on every rebuild - set `security.pam.services.sudo_local.touchIdAuth = false;` in your dotfiles' configuration.nix, then run rebuild.sh."
            statusView = pillView(text: "On", tint: .good, style: .dotWord)
        case .enabledInSudoFile:
            // Turning this off means editing /etc/pam.d/sudo, the file Apple
            // ships and replaces on a system update. This app edits
            // sudo_local and nothing else, so it says where the line is
            // rather than offering a button that would press cleanly and
            // change nothing.
            desc += " It is on via a pam_tid.so line in /etc/pam.d/sudo itself, not /etc/pam.d/sudo_local - this app only ever edits sudo_local, so remove that line by hand to turn it off."
            statusView = pillView(text: "On", tint: .good, style: .dotWord)
        case .notEnabled:
            let button = HelmButton(title: isHardeningSudo ? "Enabling\u{2026}" : "Enable",
                                    variant: .primary, target: self,
                                    action: #selector(enableSudoTouchIDClicked))
            button.isEnabled = !isHardeningSudo
            statusView = button
        case .notEnabledNixDarwin:
            desc += " This Mac is managed by nix-darwin, where /etc/pam.d/sudo_local is regenerated from your flake on every rebuild - add `security.pam.services.sudo_local.touchIdAuth = true;` to your dotfiles' configuration.nix, then run rebuild.sh."
            statusView = rowLabel("Needs dotfiles change")
        case .pamNotConfigured:
            desc += " Not available on this Mac - /etc/pam.d/sudo doesn't include sudo_local."
            statusView = rowLabel("Unavailable")
        case .checkFailed(let reason):
            desc += " Could not check status: \(reason)."
            statusView = rowLabel("Unknown")
        }

        // A manual recheck for this one row: the automatic check runs once
        // per app launch (`hasCheckedSudoTouchIDOnce`), so a fix made outside
        // the app - editing dotfiles, running `rebuild.sh` in another
        // terminal - would otherwise leave this row stale until a relaunch.
        // Hidden while a check is in flight, since re-triggering one
        // mid-check would only race itself.
        let trailing: NSView
        if sudoTouchIDStatus == .checking {
            trailing = statusView
        } else {
            let refreshButton = HelmButton(symbol: "arrow.clockwise", variant: .quiet,
                                           target: self, action: #selector(recheckSudoTouchIDClicked))
            refreshButton.toolTip = "Recheck Touch ID for sudo status"
            let combined = NSStackView(views: [statusView, refreshButton])
            combined.orientation = .horizontal
            combined.alignment = .centerY
            combined.spacing = HelmMetrics.s1 + 2
            trailing = combined
        }
        let row = SettingsRow(title: "Touch ID for sudo", description: desc, control: trailing)
        row.applyTheme(theme)
        return row
    }

    @objc private func recheckSudoTouchIDClicked() { checkSudoTouchID() }

    func checkSudoTouchID() {
        sudoTouchIDStatus = .checking
        rebuildSecuritySection()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let status = SudoTouchIDSource.checkStatus()
            DispatchQueue.main.async {
                guard let self else { return }
                self.sudoTouchIDStatus = status
                self.rebuildSecuritySection()
            }
        }
    }

    @objc private func enableSudoTouchIDClicked() {
        guard !isHardeningSudo, let onRunCommandTracked else {
            onRunCommand?("av harden sudo", "sudo av harden sudo")
            return
        }
        isHardeningSudo = true
        rebuildSecuritySection()
        onRunCommandTracked("av harden sudo", "sudo av harden sudo") { [weak self] _ in
            guard let self else { return }
            self.isHardeningSudo = false
            self.checkSudoTouchID()
        }
    }

    /// The reverse of `enableSudoTouchIDClicked`, and deliberately its twin:
    /// the same tracked Console tab (so macOS's own `sudo` prompt
    /// authenticates it), the same in-flight flag, and the same re-check on
    /// exit - which is what flips the row back with no second code path
    /// deciding that.
    @objc private func disableSudoTouchIDClicked() {
        let command = SudoTouchIDSource.disableCommand()
        guard !isDisablingSudo, let onRunCommandTracked else {
            onRunCommand?("Disable Touch ID", command)
            return
        }
        isDisablingSudo = true
        rebuildSecuritySection()
        onRunCommandTracked("Disable Touch ID", command) { [weak self] _ in
            guard let self else { return }
            self.isDisablingSudo = false
            self.checkSudoTouchID()
        }
    }

    @objc private func openVault() {
        onNavigate?(.poneglyph)
    }

    /// "1 hour", "5 minutes", "30 seconds" - a threshold a captain can read.
    ///
    /// Static and pure so a suite can assert the rounding without mounting
    /// the page.
    static func durationText(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        guard whole > 0 else { return "never" }
        if whole % 3600 == 0 {
            let hours = whole / 3600
            return "\(hours) hour\(hours == 1 ? "" : "s")"
        }
        if whole % 60 == 0 {
            let minutes = whole / 60
            return "\(minutes) minute\(minutes == 1 ? "" : "s")"
        }
        return "\(whole) second\(whole == 1 ? "" : "s")"
    }

    // MARK: - Lock thresholds and relaunch (R2-UX-08)

    /// A threshold row's description, and the one case it is not the
    /// captain's to change: an `FM_APP_LOCK_*` override for this run.
    static func thresholdDescription(_ base: String, overrideKey: String,
                                     environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        guard AppLockController.environmentOverride(overrideKey, in: environment) != nil else { return base }
        return base + " Set by \(overrideKey) for this run."
    }

    /// Fill `popUp` with `choices`, select `value`, and wire it. A value the
    /// list does not hold (an environment override) is listed too, so the
    /// control never claims a choice that is not in force.
    private func configureThresholdPopUp(_ popUp: HelmPopUpButton, choices: [TimeInterval], value: TimeInterval,
                                         overrideKey: String, label: String) -> HelmPopUpButton {
        popUp.removeAllItems()
        var values = choices
        if !values.contains(value) { values.append(value); values.sort() }
        for seconds in values {
            popUp.addItem(withTitle: Self.durationText(seconds))
            popUp.lastItem?.representedObject = seconds
        }
        if let index = values.firstIndex(of: value) { popUp.selectItem(at: index) }
        popUp.target = self
        popUp.action = #selector(lockThresholdPicked(_:))
        popUp.isEnabled = AppLockController.environmentOverride(overrideKey) == nil
        popUp.setAccessibilityLabel(label)
        return popUp
    }

    @objc private func lockThresholdPicked(_ sender: NSPopUpButton) {
        guard let seconds = sender.selectedItem?.representedObject as? TimeInterval else { return }
        if sender === lockIdlePopUp {
            AppSettings.shared.appLockIdleSeconds = seconds
        } else if sender === lockSessionPopUp {
            AppSettings.shared.appLockSessionSeconds = seconds
        }
        refreshSplitCard(.security)
    }

    func makeRelaunchButton() -> HelmButton {
        let button = HelmButton(title: "Relaunch Grand Line", variant: .secondary, symbol: "arrow.clockwise",
                                target: self, action: #selector(relaunchTapped))
        button.isHidden = true
        return button
    }

    /// A row's own control with its relaunch button after it.
    static func controlWithRelaunch(_ control: NSView, _ relaunch: HelmButton) -> NSStackView {
        let stack = NSStackView(views: [control, relaunch])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = HelmMetrics.s2
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    /// Show each relaunch button while its row has a change waiting.
    func refreshRelaunchButtons() {
        textSizeRelaunchButton.isHidden = abs(ChromeTextScale.shared.scale - ChromeTextScale.shared.launchScale) < 0.001
        for button in [textSizeRelaunchButton] {
            button.isEnabled = AppRelaunch.canRelaunch
            button.toolTip = AppRelaunch.canRelaunch ? "Quit and open Grand Line again"
                : "This copy is not an app bundle, so it cannot reopen itself. Quit and start it again."
        }
    }

    @objc private func relaunchTapped() {
        AppRelaunch.perform()
    }

    func rowLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = HelmType.caption()
        muted(label)
        return label
    }

    // MARK: - Google sign-in (fm/grandline-google-signin-lock)

    /// FA-S-01 and FA-S-02 of the 2026-12-23 review: the one plain line on
    /// what the lock does and does not protect, then the lock's reach.
    static let appLockProtectsLine = "The lock keeps people out of Grand Line\u{2019}s windows, not out of its files: your tasks, notes and hosts stay unencrypted on this Mac, and only the Poneglyph vault is encrypted."
    static let appLockFoot = appLockProtectsLine
        + " Anything that runs while the main window is not frontmost and shows or writes your data consults the same lock."

    /// What Google sign-in keeps: no token, the pin, and the last unlock's
    /// time (FA-S-01's offline window).
    static let googleSetupFoot = "Your own Desktop OAuth client, and the one account it lets in. Pinning asks Google once, here, while Grand Line is unlocked. No token from a sign-in is kept: only the pinned account and the time of the last unlock, which lets Touch ID alone open Grand Line offline for \(LockPresenter.graceDays) days after it."

    static func passwordLockDescription(googleOn: Bool) -> String {
        if googleOn {
            return "Not used while Google sign-in is on: the password saved in Automic Vault as \(VaultSource.appPasswordSecretName) does not open Grand Line. Turn Google sign-in off to use it again."
        }
        return "Off by default. When it is on, Grand Line asks for the password saved in Automic Vault as \(VaultSource.appPasswordSecretName) when it opens, after the idle time below, and after a full session. To sign in with Google instead, set it up below."
    }

    static func googleSignInDescription(pinned: Bool) -> String {
        pinned
            ? "Only your pinned Google account opens Grand Line, followed by Touch ID (or your Mac\u{2019}s login password), at every launch and every lock. Offline, Touch ID alone opens it for \(LockPresenter.graceDays) days after the last Google sign-in. While this is on, the Automic Vault password does not work."
            : "Pin an account under Google sign-in first. Until then the password lock above is the one in use."
    }

    /// The client, the pin and the two switches as they stand. Reads only
    /// what never prompts: the settings, an attributes-only Keychain query,
    /// and the pin.
    func refreshGoogleSignInRows() {
        let pinned = GoogleSignInSetup.pinnedAccount
        let googleOn = GoogleSignInSetup.usesGoogle
        let hasID = !(AppSettings.shared.appLockGoogleClientID ?? "").isEmpty
        let hasSecret = GoogleSignInSetup.hasClientSecret()
        if googleClientIDField.currentEditor() == nil {
            googleClientIDField.stringValue = AppSettings.shared.appLockGoogleClientID ?? ""
        }
        googleClientIDField.placeholderString = "Paste the Desktop client ID"
        googleSecretField.placeholderString = hasSecret ? "Paste to replace" : "Paste the client secret"
        googleSecretChip.stringValue = hasSecret ? "In the Keychain" : ""
        googleSecretChip.isHidden = !hasSecret
        if let pinned {
            pinnedAccountLabel.stringValue = pinned.email.isEmpty ? "Pinned" : pinned.email
            pinButton.title = "Change\u{2026}"
            pinButton.variant = .secondary
        } else {
            pinnedAccountLabel.stringValue = "No account pinned"
            pinButton.title = "Pin with Google\u{2026}"
            pinButton.variant = .primary
        }
        pinButton.isEnabled = hasID && hasSecret
        pinButton.toolTip = pinButton.isEnabled ? nil : "Add the client ID and the client secret first."
        // A dimmed Pin with Google… says why in the row, not only in a tooltip.
        Self.replaceDescription(of: pinnedAccountLabel.enclosingSettingsRow,
                                with: Self.pinnedAccountDescription(hasClient: hasID && hasSecret),
                                replacing: [true, false].map(Self.pinnedAccountDescription(hasClient:)))
        googleSignInSwitch.isOn = googleOn
        googleSignInRow?.isRowEnabled = pinned != nil
        Self.replaceDescription(of: googleSignInRow, with: Self.googleSignInDescription(pinned: pinned != nil),
                                replacing: [true, false].map(Self.googleSignInDescription(pinned:)))
        // While Google sign-in is on the password lock does not apply, so its
        // row is dimmed and inert (and says why), rather than a live switch
        // for a lock that will not be asked.
        appLockRow?.isRowEnabled = !googleOn
        Self.replaceDescription(of: appLockRow, with: Self.passwordLockDescription(googleOn: googleOn),
                                replacing: [true, false].map(Self.passwordLockDescription(googleOn:)))
        let theme = ThemeManager.shared.theme
        pinnedAccountLabel.textColor = pinned == nil ? HelmTheme.mutedInk(theme) : HelmTheme.nsColor(theme.chromeInkHex)
        googleSecretChip.textColor = HelmContrast.legibleTintedText(
            tintHex: HelmTint.good.hex(in: theme),
            overAnyOf: [HelmTheme.nsColor(theme.chromeBackgroundHex), HelmTheme.nsColor(theme.backgroundHex)],
            theme: theme)
    }

    /// "Pinned account". Until there is a client to sign in with, the row
    /// says what is missing, since Pin with Google… is dimmed until then.
    static func pinnedAccountDescription(hasClient: Bool) -> String {
        hasClient
            ? "The one Google account that will open Grand Line. Matched by its Google account ID, so a renamed address still matches."
            : "Add the client ID and the client secret above first. Then pin the one Google account that will open Grand Line."
    }

    /// Swaps a row's own sentence for `text`, keeping the section foot the
    /// split card appended after it (FR5-UI-08), which a plain assignment
    /// would drop.
    static func replaceDescription(of row: SettingsRow?, with text: String, replacing candidates: [String]) {
        guard let label = row?.descriptionLabel else { return }
        let current = label.stringValue
        for candidate in candidates where current.hasPrefix(candidate) {
            label.stringValue = text + String(current.dropFirst(candidate.count))
            return
        }
        label.stringValue = text
    }

    /// "Require Google sign-in". On only with an account pinned (the row is
    /// inert until then, and this guards it again). Off brings the password
    /// lock straight back - or no lock, if the password lock is off too, and
    /// that case asks first because it removes a protection.
    func googleSignInToggled() {
        if googleSignInSwitch.isOn {
            guard GoogleSignInSetup.isPinned else {
                googleSignInSwitch.isOn = false
                Feedback.report("Pin a Google account first, then turn Google sign-in on.",
                                kind: .warning, persistence: .transient, in: isViewLoaded ? view : nil)
                return
            }
            AppSettings.shared.appLockGoogleEnabled = true
            Feedback.report("Google sign-in is on. The Automic Vault password no longer opens Grand Line.",
                            kind: .done, persistence: .transient, in: isViewLoaded ? view : nil)
        } else if AppSettings.shared.appLockEnabled == false {
            let confirmed = HelmConfirm.confirm(
                title: "Turn off Google sign-in?",
                body: "The password lock is off too, so Grand Line will open without asking, and it will no longer lock when you are idle.",
                confirmTitle: "Turn Off", destructive: true, symbol: "lock.open", hue: .violet)
            if confirmed {
                AppSettings.shared.appLockGoogleEnabled = false
            } else {
                googleSignInSwitch.isOn = true
            }
        } else {
            AppSettings.shared.appLockGoogleEnabled = false
            Feedback.report("Google sign-in is off. Grand Line asks for its Automic Vault password again.",
                            kind: .done, persistence: .transient, in: isViewLoaded ? view : nil)
        }
        refreshGoogleSignInRows()
        refreshSplitCard(.security)
    }

    /// The secret field's commit: a pasted value goes to the Keychain and
    /// leaves the field. A failed write says so (GL-10), never silently.
    func commitGoogleSecretField() {
        let value = googleSecretField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        googleSecretField.stringValue = ""
        guard !value.isEmpty else { return }
        do {
            try GoogleSignInSetup.saveClientSecret(value)
            Feedback.report("The client secret is in the Keychain.", kind: .done, persistence: .transient, in: view)
        } catch {
            Feedback.report("The client secret couldn\u{2019}t be saved to the Keychain (\(error.localizedDescription)).",
                            kind: .failure, persistence: .transient, in: view)
        }
        refreshGoogleSignInRows()
        refreshSplitCard(.security)
    }

    func commitGoogleClientIDField() {
        let value = googleClientIDField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value != (AppSettings.shared.appLockGoogleClientID ?? "") else { return }
        AppSettings.shared.appLockGoogleClientID = value
        refreshGoogleSignInRows()
        refreshSplitCard(.security)
    }

    /// Pin with Google… / Change…: the lighthouse in its first-run form,
    /// over this window. A pin is replaced only once the new account is
    /// confirmed there, so cancelling keeps the old one.
    @objc func pinWithGoogleTapped() {
        onPinWithGoogle?()
    }
}

private extension NSView {
    /// The Settings row this control sits in, if any.
    var enclosingSettingsRow: SettingsRow? {
        var view = superview
        while let current = view {
            if let row = current as? SettingsRow { return row }
            view = current.superview
        }
        return nil
    }
}
