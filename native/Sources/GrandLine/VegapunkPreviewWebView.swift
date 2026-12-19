// Grand Line - native macOS app.
//
// Vegapunk, Phase 5: the one web view on the page, which shows a decision
// card's preview (`VegapunkPreview`). The page is a file a crewmate wrote, so
// it is treated as hostile, and these walls hold it in. Each is broken on
// purpose by a suite (`VegapunkCardViewSelfTest`, "the preview").
//
//   1. **It is served, not opened.** A scheme of Grand Line's own answers
//      with the bytes the source read, from memory. The web view is never
//      given a file URL or read access to any folder, so a `file://` address
//      in the page reaches nothing, and the scheme refuses every request but
//      the page's own (`VegapunkPreviewServer`).
//   2. **The content policy rides with it, as a header**
//      (`VegapunkPreview.contentPolicy`): inline script and style, inline
//      `data:` media and nothing else, and `sandbox allow-scripts`, which
//      gives the page an origin of its own with no storage.
//   3. **A content rule list blocks every request** that is not the page's
//      own scheme or inline `data:`, whatever the page asks, and nothing
//      loads until it is in place. If it does not compile the page is not
//      shown: this fails closed, as Stack Lookout's does. It is what stops a
//      `<link rel="preconnect">`, which the policy lets open a connection.
//   4. **Nothing navigates.** The page's own document is the one navigation
//      allowed, in its own frame. No link, form, refresh or script leaves it,
//      no frame inside it loads, no window opens and nothing downloads. A
//      file dropped on it is refused rather than opened.
//   5. **No bridge.** The page has no message handler, so nothing it does
//      reaches Swift, and every button is a Helm button outside it. A key
//      pressed while the page has the focus belongs to the page, so a card's
//      keys do not fire then (`VegapunkCardView.performKeyEquivalent`).
//   6. **A document-start script** (`VegapunkPreview.documentStartScript`)
//      keeps every link from being followed. That is not the same as wall 4:
//      measured, a click on a link opens a connection to the link's server
//      before WebKit asks the delegate, and neither the policy nor the rule
//      list sees it, so a page that clicks a link would reach the network
//      even though the navigation is refused. The script cancels the click
//      before WebKit acts on it, however it comes (a script, the mouse,
//      Return). It also takes away WebRTC, a network path no policy covers,
//      and the clipboard.
//   7. **Nothing is kept or offered.** A non-persistent data store, no
//      autoplay, no AirPlay, no full screen, no context menu, no link
//      preview and no magnification.
//
// It is built only when a card with a ready preview is open on a page the
// captain can see, and torn down when that card closes, the page hides or the
// app locks (`VegapunkPreviewSection`). A page whose content process ends is
// not reloaded on its own: the card says so, and Play again builds it once
// more.

import AppKit
import WebKit

final class VegapunkPreviewWebView: WKWebView {

    static let cornerRadius = HelmMetrics.rControl

    /// The page could not be shown, in the card's words.
    var onFailed: ((String) -> Void)?

    private let server: VegapunkPreviewServer
    private var generation = 0
    /// The page's own document committed, so a later failed navigation is
    /// one this view refused, not the page failing to load.
    private var committed = false
    private(set) var isTornDown = false

    #if FM_SELFTESTS
    private(set) var debugRefusedNavigations: [String] = []
    private(set) var debugRefusedWindows = 0
    private(set) var debugLoads = 0
    private(set) var debugFinished = false
    var debugServed: Int { server.served }
    var debugRefusedRequests: [String] { server.refused }
    #endif

    init(document: Data) {
        let server = VegapunkPreviewServer(document: document)
        self.server = server
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.setURLSchemeHandler(server, forURLScheme: VegapunkPreview.scheme)
        let content = WKUserContentController()
        content.addUserScript(WKUserScript(source: VegapunkPreview.documentStartScript,
                                           injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController = content
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.allowsAirPlayForMediaPlayback = false
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.preferences.isFraudulentWebsiteWarningEnabled = false
        config.preferences.isElementFullscreenEnabled = false
        // Inline script runs, as the study says a preview plays. The policy
        // keeps every other source out.
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        super.init(frame: .zero, configuration: config)
        navigationDelegate = self
        uiDelegate = self
        translatesAutoresizingMaskIntoConstraints = false
        allowsBackForwardNavigationGestures = false
        allowsMagnification = false
        allowsLinkPreview = false
        // GL-16: the page's own ring, in its rounded shape.
        focusRingType = .exterior
        wantsLayer = true
        layer?.cornerRadius = Self.cornerRadius
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        unregisterDraggedTypes()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Loading

    /// Puts the content rules in place, then loads the page. Nothing loads
    /// without them.
    func play() {
        generation += 1
        let generation = self.generation
        committed = false
        let content = configuration.userContentController
        content.removeAllContentRuleLists()
        guard let store = Self.ruleListStore() else { return failToBlock() }
        store.compileContentRuleList(forIdentifier: VegapunkPreview.ruleListIdentifier,
                                     encodedContentRuleList: VegapunkPreview.contentRules) { [weak self] list, error in
            guard let self, self.generation == generation, !self.isTornDown else { return }
            guard let list else {
                let reason = error?.localizedDescription ?? "no list"
                AppLog.ui.error("Vegapunk preview: the content rules did not compile: \(reason, privacy: .public)")
                return self.failToBlock()
            }
            content.add(list)
            self.loadDocument()
        }
    }

    private func loadDocument() {
        let url = VegapunkPreview.documentURL
        // Served from memory by `VegapunkPreviewServer`, so nothing leaves the
        // app. It still asks the gate, as every load in another process does.
        guard NetworkGate.allowsOutOfProcessLoad(url) else { return }
        #if FM_SELFTESTS
        debugLoads += 1
        #endif
        self.load(URLRequest(url: url))
    }

    private func failToBlock() {
        onFailed?("Grand Line could not put its network block in place, so the preview was not loaded.")
    }

    /// Stops the page for good: nothing it started runs on, and the view
    /// leaves its stage.
    func tearDown() {
        generation += 1
        isTornDown = true
        onFailed = nil
        stopLoading()
        navigationDelegate = nil
        uiDelegate = nil
        configuration.userContentController.removeAllContentRuleLists()
        configuration.userContentController.removeAllUserScripts()
        removeFromSuperview()
    }

    /// WebKit's own store, or a scratch one in a self-test or tour process.
    private static func ruleListStore() -> WKContentRuleListStore? {
        guard ExternalToolGuard.isActive else { return .default() }
        let folder = AppPaths.dataRoot().appendingPathComponent("webkit-content-rules", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return WKContentRuleListStore(url: folder)
    }

    func applyTheme(_ theme: HelmTheme) {
        appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
        underPageBackgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex)
        layer?.borderColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
    }

    // MARK: What the page cannot do

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: Self.cornerRadius, yRadius: Self.cornerRadius).fill()
    }

    /// WebKit registers for drops when it is built and again when it joins a
    /// window. A dropped file would be a navigation away from the page.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        unregisterDraggedTypes()
    }

    /// No context menu: its items open links, download files and send text
    /// to services, which a preview has no use for.
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        menu.removeAllItems()
        super.willOpenMenu(menu, with: event)
    }
}

// MARK: - Navigation

extension VegapunkPreviewWebView: WKNavigationDelegate {

    /// The page's own document, in its own frame, and nothing else
    /// (`VegapunkPreview.allowsNavigation`).
    ///
    /// The async form, as `ReaderArticleExtractor`'s: the SDKs declare the
    /// completion-handler one with different attributes.
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let allowed = VegapunkPreview.allowsNavigation(to: navigationAction.request.url,
                                                       mainFrame: navigationAction.targetFrame?.isMainFrame == true,
                                                       download: navigationAction.shouldPerformDownload)
        #if FM_SELFTESTS
        if !allowed { debugRefusedNavigations.append(navigationAction.request.url?.absoluteString ?? "?") }
        #endif
        return allowed ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        committed = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        #if FM_SELFTESTS
        debugFinished = true
        #endif
    }

    /// Before the page committed, its own document did not load. After, it
    /// is a navigation this view refused, which is not a failure.
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        guard !committed, (error as NSError).code != NSURLErrorCancelled else { return }
        onFailed?("The preview did not load: \(error.localizedDescription)")
    }

    /// Not reloaded on its own: a page that ends its own process would do it
    /// again.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        AppLog.ui.error("Vegapunk preview: the page's content process ended")
        onFailed?("The preview stopped. Play again loads it once more.")
    }
}

// MARK: - Windows, panels and devices

extension VegapunkPreviewWebView: WKUIDelegate {

    /// No new window, from a link, a script or a form.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        #if FM_SELFTESTS
        debugRefusedWindows += 1
        #endif
        return nil
    }

    /// No camera and no microphone.
    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        .deny
    }

    /// No file chooser: the page reads nothing of the captain's.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        nil
    }
}

// MARK: - The scheme

/// Serves the one page from memory, with its policy as a header, and refuses
/// every other request made to the scheme.
final class VegapunkPreviewServer: NSObject, WKURLSchemeHandler {

    private let document: Data

    #if FM_SELFTESTS
    private(set) var served = 0
    private(set) var refused: [String] = []
    #endif

    init(document: Data) {
        self.document = document
        super.init()
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let url = urlSchemeTask.request.url
        guard let url, VegapunkPreview.isDocument(url),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                             headerFields: VegapunkPreview.responseHeaders) else {
            #if FM_SELFTESTS
            refused.append(url?.absoluteString ?? "?")
            #endif
            urlSchemeTask.didFailWithError(URLError(.resourceUnavailable))
            return
        }
        #if FM_SELFTESTS
        served += 1
        #endif
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(document)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}
