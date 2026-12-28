// Grand Line - native macOS app.
//
// The two cells Poneglyph's credential table needs beyond `HelmDataTable`'s
// own: the live 2FA code, and a row's Reveal and Copy.
//
// Secrets › Secrets is the prototype's table (`CredentialVaultController`'s
// "The presentation" extension), and its rows are `CredentialRowModel`s. Both
// cells keep two rules exactly, because they are the captain's own:
//
//   - **Reveal and Copy are separate, with their own icons.** Reveal shows the
//     value on the row and never touches the clipboard; Copy writes the
//     clipboard and never puts the value on screen ("I don't always want to
//     reveal when I copy, for example while screen sharing").
//   - **A 2FA code is read from `TOTPTicker.shared.now`**, the one clock every
//     surface that draws a code uses, and a click copies exactly the code on
//     screen.

import AppKit

/// The live 2FA code: the countdown ring and the code, which copies itself.
final class CredentialTOTPCell: NSView {
    private let ring = TOTPRingView()
    private let codeButton = HelmButton(title: "", variant: .quiet, size: .small, symbol: "doc.on.doc")
    var onCopy: (() -> Void)?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        codeButton.target = self
        codeButton.action = #selector(copyClicked)
        codeButton.setContentHuggingPriority(.required, for: .horizontal)
        codeButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        let stack = NSStackView(views: [ring, codeButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = HelmMetrics.s1
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The ring and the code from one instant of the app's one clock. Called
    /// when the row is built and on every tick of `TOTPTicker`, so both paths
    /// draw the same thing.
    func update(_ config: VaultTOTP, now: Date, theme: HelmTheme) {
        let remaining = TOTP.secondsRemaining(config, at: now)
        ring.fraction = TOTP.fractionRemaining(config, at: now)
        ring.secondsText = "\(remaining)"
        ring.applyTheme(theme, urgent: remaining <= 5)
        if let code = TOTP.code(config, at: now) {
            codeButton.title = TOTP.grouped(code)
            codeButton.symbolName = "doc.on.doc"
            codeButton.accessibilityLabelOverride = nil
            codeButton.isEnabled = true
            codeButton.toolTip = "Copy this 2FA code - it changes in \(remaining)s"
            ring.setAccessibilityLabel("Two-factor code expires in \(remaining) seconds")
        } else {
            // FA-UX-10: one word and no copy glyph - there is nothing to
            // copy, and "Seed unreadable" with the glyph drew 157pt in a
            // 150pt column. The tooltip and VoiceOver carry the reason.
            codeButton.title = "Unreadable"
            codeButton.symbolName = nil
            codeButton.accessibilityLabelOverride = "2FA seed unreadable - edit the credential to fix"
            codeButton.isEnabled = false
            codeButton.toolTip = "This credential's stored 2FA seed is not valid base32 - edit it to fix"
            ring.fraction = 0
            ring.secondsText = "!"
        }
    }

    @objc private func copyClicked() { onCopy?() }

    #if FM_SELFTESTS
    var debugCodeButton: HelmButton { codeButton }
    var debugRing: TOTPRingView { ring }
    #endif
}

/// A credential row's always-visible controls: the Touch ID mark, Reveal and
/// Copy. A secure note has neither Reveal nor Copy - it is prose, read in the
/// inspector, never pasted.
///
/// FA-UX-10: at rest Copy is the clipboard glyph it always was, because the
/// captain asked for Reveal and Copy on every row, with their own icons. On
/// the row under the pointer, and on the selected row, it says what it
/// copies instead - "Copy password", in the category's own word
/// (`CredentialCategory.secretNoun`) - so it can never be taken for the user
/// name. The user name has its own Copy in the row's ⋯ menu and on ⌥⌘C
/// rather than a second button here: every row reserves the hovered row's
/// width, and a second labelled button pushed the Tags column out of the
/// table at the default window size.
final class CredentialRowControls: NSView, HelmDataTableRowAccessory {
    private let touchID = NSImageView()
    private let revealButton = HelmButton(title: "", variant: .quiet, size: .small, symbol: "eye")
    private let copyButton = HelmButton(title: "", variant: .quiet, size: .small, symbol: "doc.on.doc")
    private var reveal: (() -> Void)?
    private var copy: (() -> Void)?
    private let secretNoun: String
    private(set) var isEmphasized = false

    init(requiresTouchID: Bool, isRevealed: Bool,
         reveal: (() -> Void)?, copy: (() -> Void)?, secretNoun: String = "password", theme: HelmTheme) {
        self.reveal = reveal
        self.copy = copy
        self.secretNoun = secretNoun
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        touchID.image = HelmSymbol.image("touchid", pointSize: HelmType.scaled(11), weight: .semibold)
        touchID.imageScaling = .scaleProportionallyUpOrDown
        touchID.contentTintColor = HelmTheme.mutedInk(theme)
        touchID.toolTip = "Requires Touch ID to reveal"
        touchID.isHidden = !requiresTouchID
        revealButton.symbolName = isRevealed ? "eye.slash" : "eye"
        revealButton.tint = isRevealed ? .warn : nil
        revealButton.toolTip = isRevealed
            ? "Hide the \(secretNoun) again (this never touched the clipboard)"
            : "Show the \(secretNoun) on this row - does not copy it"
        revealButton.accessibilityLabelOverride = isRevealed ? "Hide \(secretNoun)" : "Reveal \(secretNoun)"
        revealButton.isHidden = reveal == nil
        revealButton.target = self
        revealButton.action = #selector(revealClicked)
        copyButton.toolTip = "Copy the \(secretNoun) to the clipboard (\u{2318}C) - does not show it on screen"
        copyButton.accessibilityLabelOverride = "Copy \(secretNoun)"
        copyButton.isHidden = copy == nil
        copyButton.target = self
        copyButton.action = #selector(copyClicked)
        for view in [touchID, revealButton, copyButton] as [NSView] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        let stack = NSStackView(views: [touchID, revealButton, copyButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = HelmMetrics.s1
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The hovered or selected row: Copy says what it copies, in words
    /// rather than the glyph.
    func setRowEmphasized(_ emphasized: Bool) {
        guard emphasized != isEmphasized else { return }
        isEmphasized = emphasized
        copyButton.title = emphasized ? "Copy \(secretNoun)" : ""
        copyButton.symbolName = emphasized ? nil : "doc.on.doc"
    }

    /// The widest these controls get, with the words showing or at rest,
    /// for the table's actions column.
    static func widestFittingWidth(secretNoun: String, emphasized: Bool) -> CGFloat {
        let controls = CredentialRowControls(requiresTouchID: true, isRevealed: false, reveal: {}, copy: {},
                                             secretNoun: secretNoun, theme: ThemeManager.shared.theme)
        controls.setRowEmphasized(emphasized)
        return controls.fittingSize.width.rounded(.up)
    }

    @objc private func revealClicked() { reveal?() }
    @objc private func copyClicked() { copy?() }

    #if FM_SELFTESTS
    var debugRevealButton: HelmButton? { revealButton.isHidden ? nil : revealButton }
    var debugCopyButton: HelmButton? { copyButton.isHidden ? nil : copyButton }
    var debugTouchIDShown: Bool { !touchID.isHidden }
    /// The Touch ID glyph itself, so a suite can measure it against Reveal
    /// and Copy.
    var debugTouchIDView: NSImageView? { touchID.isHidden ? nil : touchID }
    #endif
}
