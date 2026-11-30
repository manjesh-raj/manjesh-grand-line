// Grand Line - native macOS app.
//
// The web view a Stack Lookout tab shows its page in: the transport for
// `StackLookoutBridge`, and the locks that keep a page loaded from a local
// checkout off the network.
//
// ## Two locks, because the page is not ours
//
// Excalidraw's and Monaco's pages are committed here, so their CSP is a fact
// this repository reviews. Stack Lookout's page is whatever its checkout holds
// today (`StackLookoutCheckout.swift`'s header). So:
//
//   1. `StackLookoutCheckoutCheck` refuses a page whose own policy names
//      anything beyond its own files, before it is loaded.
//   2. This view installs a `WKContentRuleList` that blocks every request
//      that is not a `file:`, `data:` or `about:` URL, whatever the page's
//      policy says, and loads nothing until that list is in place. If the
//      list does not compile, the page is not loaded: this fails closed, as
//      DevOps Hub's confinement does (S-04).
//
// Read access is scoped to the checkout's `dist/ui` folder, the navigation
// policy refuses anything that leaves it (WebKit has no CSP `navigate-to`,
// so a policy alone would not), and the data store is non-persistent, so the
// page keeps nothing between launches.
//
// ## Gating
//
// The same discipline as `WhiteboardWebView`: nothing loads until the tab is
// built, WebKit's own visibility stops compositing when the tab is hidden,
// and the page is told (`suspend`/`resume`) so it pauses its transitions.
// The page runs nothing on a timer (its design says so), which is what makes
// a hidden tab free.

import AppKit
import WebKit

final class StackLookoutWebView: WKWebView {

    static let messageHandlerName = "stackLookout"

    let bridge: StackLookoutBridge
    /// The page could not be loaded, or its content process ended twice in a
    /// row. The message is what the tab shows.
    var onLoadFailed: ((String) -> Void)?

    /// The folder the page may read and navigate within.
    private(set) var uiDirectory: URL?
    private var indexURL: URL?
    private(set) var isSuspended = false
    private var occlusionObserver: NSObjectProtocol?
    private var windowOccluded = false
    private var crashes: [Date] = []
    private var loadGeneration = 0

    init(bridge: StackLookoutBridge = StackLookoutBridge()) {
        self.bridge = bridge
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let content = WKUserContentController()
        config.userContentController = content
        super.init(frame: .zero, configuration: config)
        content.add(StackLookoutMessageProxy(target: self), name: Self.messageHandlerName)
        translatesAutoresizingMaskIntoConstraints = false
        underPageBackgroundColor = .clear
        navigationDelegate = self
        bridge.evaluate = { [weak self] script, done in
            guard let self else { return done(StackLookoutBridgeError(message: "The Stack Lookout tab was closed.")) }
            self.evaluateJavaScript(script) { _, error in done(error) }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        configuration.userContentController.removeScriptMessageHandler(forName: Self.messageHandlerName)
    }

    /// Puts the display gate in front of whatever `onReady` the session set:
    /// a page that became ready while its tab was hidden must not come up
    /// live. Called once, after the session exists.
    func chainReadyHandler() {
        let sessionReady = bridge.onReady
        bridge.onReady = { [weak self] in
            self?.refreshDisplayGating(force: true)
            sessionReady?()
        }
    }

    // MARK: Loading

    /// Loads `checkout`'s page once the local-only rules are installed.
    func load(_ checkout: StackLookoutCheckout) {
        loadGeneration += 1
        let generation = loadGeneration
        uiDirectory = checkout.uiDirectory
        indexURL = checkout.indexURL
        crashes = []
        bridge.reset(reason: "The Stack Lookout page is being reloaded.")
        let content = configuration.userContentController
        content.removeAllContentRuleLists()
        Self.compileRules { [weak self] list in
            guard let self, self.loadGeneration == generation else { return }
            guard let list else {
                AppLog.ui.error("Stack Lookout: the local-only content rules did not compile, so the page was not loaded")
                self.onLoadFailed?("Grand Line could not put its network block in place, so it did not load the page.")
                return
            }
            content.add(list)
            self.loadFileURL(checkout.indexURL, allowingReadAccessTo: checkout.uiDirectory)
        }
    }

    /// Unloads the page: a checkout that stopped being usable.
    func unload() {
        loadGeneration += 1
        uiDirectory = nil
        indexURL = nil
        bridge.reset(reason: "The Stack Lookout page was closed.")
        if url != nil { loadHTMLString("", baseURL: nil) }
    }

    /// Block everything, then let local files and page-local schemes back
    /// through. `data:` is the page's own inline icons (its CSP allows
    /// `img-src data:`).
    static let contentRules: String = {
        let allowed = ["^file:", "^data:", "^about:"]
        let rules: [[String: Any]] = [["trigger": ["url-filter": ".*"], "action": ["type": "block"]]]
            + allowed.map { ["trigger": ["url-filter": $0], "action": ["type": "ignore-previous-rules"]] }
        let data = (try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "[]"
    }()

    static let ruleListIdentifier = "grandline.stacklookout.local-only"

    static func compileRules(completion: @escaping (WKContentRuleList?) -> Void) {
        guard let store = ruleListStore() else { return completion(nil) }
        store.compileContentRuleList(forIdentifier: ruleListIdentifier,
                                     encodedContentRuleList: contentRules) { list, error in
            if let error {
                AppLog.ui.error("Stack Lookout content rules: \(error.localizedDescription, privacy: .public)")
            }
            DispatchQueue.main.async { completion(list) }
        }
    }

    /// WebKit's own store, or a scratch one in a self-test or tour process.
    private static func ruleListStore() -> WKContentRuleListStore? {
        guard ExternalToolGuard.isActive else { return .default() }
        let folder = AppPaths.dataRoot().appendingPathComponent("webkit-content-rules", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return WKContentRuleListStore(url: folder)
    }

    fileprivate func handle(message body: Any) {
        bridge.handle(message: body)
    }

    // MARK: Display gating

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        registerOcclusionObserver()
        refreshDisplayGating()
    }

    override func viewDidHide() {
        super.viewDidHide()
        refreshDisplayGating()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        refreshDisplayGating()
    }

    private func registerOcclusionObserver() {
        if let occlusionObserver {
            NotificationCenter.default.removeObserver(occlusionObserver)
            self.occlusionObserver = nil
        }
        windowOccluded = false
        guard let window else { return }
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] note in
            guard let self else { return }
            if let w = note.object as? NSWindow { self.windowOccluded = !w.occlusionState.contains(.visible) }
            self.refreshDisplayGating()
        }
    }

    /// The same derivation as `WhiteboardWebView.isOnScreen`.
    var isOnScreen: Bool {
        guard let window, window.isVisible, !window.isMiniaturized else { return false }
        return !windowOccluded && !isHiddenOrHasHiddenAncestor
    }

    func refreshDisplayGating(force: Bool = false) {
        let shouldSuspend = !isOnScreen
        guard force || shouldSuspend != isSuspended else { return }
        isSuspended = shouldSuspend
        guard bridge.isReady else { return }
        bridge.call(shouldSuspend ? .suspend : .resume)
    }
}

/// Breaks the `WKUserContentController` -> handler -> web view retain cycle.
private final class StackLookoutMessageProxy: NSObject, WKScriptMessageHandler {
    private weak var target: StackLookoutWebView?
    init(target: StackLookoutWebView) { self.target = target }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.handle(message: message.body)
    }
}

// MARK: - Navigation

extension StackLookoutWebView: WKNavigationDelegate {

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { return decisionHandler(.cancel) }
        if let uiDirectory, WebNavigationPolicy.allowsFileURL(url, under: uiDirectory) {
            return decisionHandler(.allow)
        }
        // The blank document `unload` puts in place.
        if url.absoluteString == "about:blank" { return decisionHandler(.allow) }
        decisionHandler(.cancel)
        AppLog.ui.info("Stack Lookout: refused a navigation leaving the page (\(url.scheme ?? "?", privacy: .public))")
        // A link the captain clicked to a web page opens in the browser, as
        // the Whiteboard's do. Anything the page tried by itself is dropped.
        if navigationAction.navigationType == .linkActivated {
            WebNavigationPolicy.openExternally(url, from: "Stack Lookout")
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // One ended process is reloaded. A second within a minute stops there
        // rather than starting content processes forever.
        let now = Date()
        crashes = crashes.filter { now.timeIntervalSince($0) < 60 } + [now]
        bridge.reset(reason: "The Stack Lookout page stopped.")
        guard crashes.count < 2, let indexURL, let uiDirectory else {
            onLoadFailed?("The Stack Lookout page stopped twice in a minute, so Grand Line stopped reloading it.")
            return
        }
        AppLog.ui.error("Stack Lookout: the page's content process ended - reloading it")
        loadFileURL(indexURL, allowingReadAccessTo: uiDirectory)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // A navigation this view cancelled surfaces here too, and is not a
        // lost page (the Whiteboard's reload-loop lesson).
        if (error as NSError).code == NSURLErrorCancelled { return }
        onLoadFailed?("The Stack Lookout page did not load: \(error.localizedDescription)")
    }
}
