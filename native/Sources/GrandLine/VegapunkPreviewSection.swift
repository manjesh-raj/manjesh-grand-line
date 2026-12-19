// Grand Line - native macOS app.
//
// Vegapunk, Phase 5: a decision card's Preview section, between its body and
// its questions, where the study's mockup puts it.
//
// A ready preview plays in a stage of fixed height (`VegapunkPreviewWebView`),
// with Play again under it and a caption saying what the page can and cannot
// do. Every other state is one calm line: "No preview declared", "Not known
// whether a preview is declared", or why a declared preview is not shown
// (`VegapunkPreview.words(for:)`). A preview over the cap adds Show in
// Finder, which selects the file and opens nothing.
//
// **The page lives only while it can be seen.** `setLive(_:)` follows the
// Vegapunk page's own activity (shown, on screen, unlocked), so the web view
// is built when a card with a ready preview is open on a visible page, and
// torn down when the card changes, the page hides or the app locks (GL-13,
// GL-09). The same preview shown again after a reading is the same page: it
// is not reloaded, so it does not play again on every refresh.
//
// Every label wraps at this view's own width (gotcha (22)). The stage's
// height is the one fixed size, and the card it sits in scrolls.

import AppKit

final class VegapunkPreviewSection: NSView {

    static let stageHeight: CGFloat = 280
    static let headingWords = "Preview"

    private let column = NSStackView()
    private let heading = VegapunkMergeStory.heading(VegapunkPreviewSection.headingWords)
    private let stage = NSView()
    let playRow = VegapunkQuietButtonRow(title: "Play again", symbol: "arrow.counterclockwise")
    private let captionLabel = NSTextField(wrappingLabelWithString: VegapunkPreview.captionWords)
    private let lineLabel = NSTextField(wrappingLabelWithString: "")
    let revealRow = VegapunkQuietButtonRow(title: "Show in Finder", symbol: "folder")

    private(set) var state: VegapunkPreviewState = .none
    private(set) var webView: VegapunkPreviewWebView?
    private(set) var isLive = false
    /// Why the page could not be shown, until Play again or another preview.
    private(set) var failure: String?
    private var theme: HelmTheme = ThemeManager.shared.theme

    /// Selects a preview over the cap in Finder, and opens nothing. A suite
    /// records the URL instead.
    var onReveal: (URL) -> Void = { url in NSWorkspace.shared.activateFileViewerSelecting([url]) }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s2
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        for label in [captionLabel, lineLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        captionLabel.font = HelmType.caption()
        lineLabel.font = HelmType.body()
        lineLabel.isSelectable = true
        stage.translatesAutoresizingMaskIntoConstraints = false
        stage.heightAnchor.constraint(equalToConstant: Self.stageHeight).isActive = true
        let views: [NSView] = [heading, stage, playRow, captionLabel, lineLabel, revealRow]
        for view in views {
            column.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        column.setCustomSpacing(HelmMetrics.s1, after: heading)
        column.setCustomSpacing(HelmMetrics.s1, after: playRow)
        playRow.button.target = self
        playRow.button.action = #selector(playAgain)
        playRow.button.toolTip = "Load the preview again, from the start"
        revealRow.button.target = self
        revealRow.button.action = #selector(reveal)
        revealRow.button.toolTip = "Select the file in Finder"
        render()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Showing

    /// A card's preview. The same preview again keeps the page as it is.
    func show(_ state: VegapunkPreviewState, theme: HelmTheme) {
        if state != self.state {
            self.state = state
            failure = nil
            tearDownPage()
        }
        applyTheme(theme)
        render()
        syncPage()
    }

    /// No card, or a card with no Preview section.
    func clear() {
        state = .none
        failure = nil
        tearDownPage()
        render()
    }

    /// Whether the page the card is on can be seen. The web view exists only
    /// while it can.
    func setLive(_ live: Bool) {
        isLive = live
        syncPage()
    }

    /// The window's first responder is the page, so a key pressed now is the
    /// page's and not the card's.
    var ownsFocus: Bool {
        guard let page = webView, let responder = window?.firstResponder as? NSView else { return false }
        return responder === page || responder.isDescendant(of: page)
    }

    private var isReady: Bool {
        if case .ready = state { return true }
        return false
    }

    private func render() {
        let showsPage = isReady && failure == nil
        let words = failure ?? VegapunkPreview.words(for: state)
        stage.isHidden = !showsPage
        captionLabel.isHidden = !showsPage
        // Offered after a failure too, so a page that stopped can be tried
        // once more.
        playRow.isHidden = !isReady
        lineLabel.stringValue = words ?? ""
        lineLabel.isHidden = words == nil
        if case .tooLarge = state { revealRow.isHidden = false } else { revealRow.isHidden = true }
        needsLayout = true
    }

    private func syncPage() {
        guard isLive, failure == nil, case .ready(let document) = state else {
            tearDownPage()
            return
        }
        if webView == nil { buildPage(document) }
    }

    private func buildPage(_ document: VegapunkPreviewDocument) {
        let page = VegapunkPreviewWebView(document: document.data)
        page.onFailed = { [weak self, weak page] words in
            guard let self, let page, page === self.webView else { return }
            self.failure = words
            self.tearDownPage()
            self.render()
        }
        stage.addSubview(page)
        NSLayoutConstraint.activate([
            page.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            page.topAnchor.constraint(equalTo: stage.topAnchor),
            page.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
        ])
        page.setAccessibilityLabel("Preview, \(document.url.lastPathComponent)")
        page.applyTheme(theme)
        webView = page
        #if FM_SELFTESTS
        debugPagesBuilt += 1
        #endif
        page.play()
    }

    private func tearDownPage() {
        guard let page = webView else { return }
        webView = nil
        page.tearDown()
    }

    @objc private func playAgain() {
        guard isReady else { return }
        failure = nil
        tearDownPage()
        render()
        syncPage()
    }

    @objc private func reveal() {
        guard case .tooLarge(_, let url) = state else { return }
        onReveal(url)
    }

    // MARK: Theme and layout

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let muted = HelmContrast.legible(HelmTheme.mutedInk(theme), over: surface)
        heading.textColor = muted
        captionLabel.textColor = muted
        lineLabel.textColor = muted
        webView?.applyTheme(theme)
    }

    /// Gotcha (22): each label wraps at this view's width, which the card's
    /// column decides.
    override func layout() {
        super.layout()
        let width = max(0, bounds.width.rounded(.down))
        var changed = false
        for label in [captionLabel, lineLabel] where abs(label.preferredMaxLayoutWidth - width) > 0.5 {
            label.preferredMaxLayoutWidth = width
            label.invalidateIntrinsicContentSize()
            changed = true
        }
        if changed { super.layout() }
    }

    #if FM_SELFTESTS
    /// How many web views this section has built, so a suite can tell the
    /// same page from a page built again.
    private(set) var debugPagesBuilt = 0
    var debugLine: String { lineLabel.isHidden ? "" : lineLabel.stringValue }
    var debugCaption: String { captionLabel.isHidden ? "" : captionLabel.stringValue }
    var debugStageShown: Bool { !stage.isHidden }
    var debugStage: NSView { stage }
    var debugHeading: NSTextField { heading }
    var debugLineLabel: NSTextField { lineLabel }
    var debugCaptionLabel: NSTextField { captionLabel }
    #endif
}

/// One quiet button at a column's leading edge, its image on the edge as a
/// fold's chevron is (`VegapunkFold.inkLead`). Its hover pill reaches into
/// the card's margin, as a fold's does.
final class VegapunkQuietButtonRow: NSView {

    let button: HelmButton
    private var leading: NSLayoutConstraint?

    init(title: String, symbol: String) {
        button = HelmButton(title: title, variant: .quiet, size: .small, symbol: symbol)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        let leading = button.leadingAnchor.constraint(equalTo: leadingAnchor)
        NSLayoutConstraint.activate([
            leading,
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
            button.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
        ])
        self.leading = leading
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layout() {
        let lead = VegapunkFold.inkLead(of: button)
        if let leading, abs(leading.constant - lead) > 0.25 { leading.constant = lead }
        super.layout()
    }
}
