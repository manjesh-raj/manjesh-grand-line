// Grand Line - native macOS app.
//
// FA-UX-10 of the 2026-12-23 full-app review: a vault row's copies say which
// field they take. Each row used to end in an eye, a clipboard and "…", and
// nothing said whether the clipboard copied the password or the user name.
// In a password manager, copying the wrong field into the wrong window is the
// mistake to avoid.
//
// The row's half is `CredentialRowControls`: on the hovered or selected row,
// Copy reads "Copy password" rather than showing the glyph, and the row's ⋯
// menu lists "Copy password" and "Copy user name". This file is the
// keyboard's half and the words they share:
//
//   - **⌘C** is Edit > Copy, the standard `copy:`. A field being edited
//     answers it first, so it reaches this controller only when the table has
//     the keyboard, and then it copies the selected row's value.
//   - **⌥⌘C** is Edit > Copy User Name. ⇧⌘C, which other password managers
//     use, was already Log Analyzer > Copy Analysis - a menu chord this app
//     declares once (`NavigationCoherenceSelfTest`), and one that works from
//     every page, so the vault does not take it.
//   - The confirmation names the field and the clear: "Password copied,
//     clears in 30 seconds".
//
// Both keyboard copies refuse while the app or the vault is locked, and for a
// secure note, which is never copied.

import AppKit

extension CredentialVaultController {

    /// The actions column: the row controls with their words showing, then
    /// ⋯, then the table's own trailing inset. Measured from the controls
    /// themselves, so a longer word cannot push ⋯ out of the column.
    /// The 2FA column: the widest its cell draws (a live code with its ring
    /// and copy glyph, 108pt) and the cell's inset either side, rounded up.
    /// `CredentialVaultViewSelfTest` measures the live and the unreadable
    /// cell and fails if either outgrows it.
    static let twoFactorColumnWidth: CGFloat = 130

    /// The actions column with a row's words showing, and the compact one the
    /// table falls back to when it is too narrow for them.
    static var actionsColumnWidth: CGFloat { actionsWidth(emphasized: true) }
    static var compactActionsColumnWidth: CGFloat { actionsWidth(emphasized: false) }

    private static func actionsWidth(emphasized: Bool) -> CGFloat {
        let controls = CredentialCategory.allCases
            .map { CredentialRowControls.widestFittingWidth(secretNoun: $0.secretNoun, emphasized: emphasized) }
            .max() ?? 0
        let overflow = HelmButton(title: "", variant: .quiet, size: .small, symbol: "ellipsis").fittingSize.width
        return (controls + HelmMetrics.s1 + overflow + HelmDataTable.edgeInset).rounded(.up)
    }

    /// "Password copied, clears in 30 seconds", or "User name copied" for a
    /// copy with no clear.
    static func copiedMessage(noun: String, clearsAfter seconds: Int) -> String {
        let name = noun.prefix(1).uppercased() + noun.dropFirst()
        guard seconds > 0 else { return "\(name) copied" }
        let when: String
        if seconds % 60 == 0 {
            when = seconds == 60 ? "1 minute" : "\(seconds / 60) minutes"
        } else {
            when = seconds == 1 ? "1 second" : "\(seconds) seconds"
        }
        return "\(name) copied, clears in \(when)"
    }

    /// The selected credential, when the keyboard may copy from it now.
    var keyboardCopyTarget: VaultCredential? {
        guard !AppLockGate.shared.isLocked, store.isUnlocked, let id = selectedID,
              let credential = store.credential(id: id), credential.kind != .secureNote else { return nil }
        return credential
    }

    /// Edit > Copy (⌘C): the selected row's value.
    @objc func copy(_ sender: Any?) {
        guard let credential = keyboardCopyTarget else { return }
        copyValue(id: credential.id)
    }

    /// Edit > Copy User Name (⌥⌘C): the selected row's account.
    @objc func copyUserName(_ sender: Any?) {
        guard let credential = keyboardCopyTarget else { return }
        copyAccount(id: credential.id)
    }
}

extension CredentialVaultController: NSMenuItemValidation {

    /// Both copies are greyed out with nothing to copy. A key press on a
    /// greyed-out item is the system's own beep, so the actions need none.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copy(_:)): return keyboardCopyTarget.map { !$0.secret.isEmpty } ?? false
        case #selector(copyUserName(_:)): return keyboardCopyTarget.map { !$0.account.isEmpty } ?? false
        default: return true
        }
    }
}
