// Grand Line - native macOS app.
//
// FR5-O-02 of full review 5: Settings › Backup & Restore's Storage row.
//
// GL-35 says nothing is unbounded. The two stores full review 4 added that
// grow with use now each have a limit or a clean-up: an article's text is
// capped (FR5-S-04), and an article or a recording goes when its link or its
// memo page does (FR5-B-03). What was left is that neither folder's size was
// shown anywhere, and article text could not be given back without deleting
// the links. This row shows both sizes and offers "Clear Saved Article
// Text…", which keeps the highlights (`ReaderArticleStore.clearSavedText`).

import AppKit

extension SettingsController {

    static let storageRowTitle = "Saved article text & voice memos"
    static let clearArticleTextTitle = "Clear Saved Article Text\u{2026}"

    #if FM_SELFTESTS
    /// Answers the confirm in a suite, which can present no modal.
    static var debugConfirmClearArticleText: Bool?
    #endif

    func buildStorageSection() -> SettingsSection {
        let clear = HelmButton(title: Self.clearArticleTextTitle, variant: .secondary,
                               target: self, action: #selector(clearArticleTextClicked))
        clear.isEnabled = false
        clearArticleTextButton = clear
        let row = SettingsRow(title: Self.storageRowTitle, description: storageText(), more: Self.storageMore,
                              control: clear)
        storageRow = row
        return SettingsSection(heading: "Storage on this Mac", group: SettingsGroup(rows: [row]),
                               foot: "Clearing keeps your highlights and the links. Open a cleared page and choose Try again to read its text again.")
    }

    /// The sizes, measured by `measureBackupContents` off the main thread:
    /// a two-line readout, one line per folder (FA-UX-12).
    func storageText() -> String {
        guard let local = localOnlyMeasurement else { return "Measuring\u{2026}" }
        return "Article text and highlights: \(local.articles.phrase)\nVoice memo recordings: \(local.memos.phrase)"
    }

    /// FA-UX-12: the limits, behind the row's More.
    static let storageMore = "An article\u{2019}s text is capped at about 2 MB, and each goes when its link or memo "
        + "page is deleted."

    func refreshStorageRow() {
        storageRow?.descriptionLabel?.stringValue = storageText()
        let articles = localOnlyMeasurement?.articles
        clearArticleTextButton?.isEnabled = (articles?.files ?? 0) > 0 && articles?.unreadable == false
        lastPageWidth = 0
        pageWidthMayHaveChanged()
    }

    @objc func clearArticleTextClicked() {
        let usage = localOnlyMeasurement?.articles.phrase ?? "the saved article text"
        let confirmed: Bool
        #if FM_SELFTESTS
        if let answer = Self.debugConfirmClearArticleText {
            confirmed = answer
        } else {
            confirmed = Self.confirmClearArticleText(usage: usage)
        }
        #else
        confirmed = Self.confirmClearArticleText(usage: usage)
        #endif
        guard confirmed else { return }
        let directory = GrandLineServices.shared.backupRoots?.readingListArticles ?? ReaderArticleStore().directory
        clearArticleTextButton?.isEnabled = false
        // Off the main thread: one read and one write per saved article.
        Task { [weak self] in
            let cleared = await Task.detached(priority: .userInitiated) {
                ReaderArticleStore(directory: directory).clearSavedText()
            }.value
            guard let self else { return }
            Feedback.report("Cleared the text of \(CountWords.counted(cleared, "saved article"))",
                            kind: .done, persistence: .transient, in: self.view)
            self.measureBackupContents()
        }
    }

    private static func confirmClearArticleText(usage: String) -> Bool {
        DestructiveConfirm.confirm(
            message: "Clear the saved article text?",
            detail: "Reader mode's copy of every saved page goes (\(usage)). Your links and highlights stay. "
                + "A page's text can be read again with Try again in the reader, if the page is still there.",
            confirmTitle: "Clear Text")
    }
}
