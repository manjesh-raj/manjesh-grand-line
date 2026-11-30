// Grand Line - native macOS app.
//
// The Tools page's Stack Lookout tab, live: a real `ToolsController` in a
// real (off-screen) window opens a Stack Lookout tab, which loads a page into
// a real `WKWebView` from a fake checkout (`StackLookoutFixtures`) and talks
// to it over the real bridge. The page is a few lines that speak the bridge
// and record what they were told, so every check reads the page's own state
// back out of WebKit:
//
// - the page is loaded from the checkout's `dist/ui` and answers `ready`,
// - the host hides the page's theme button and fills its dropdown,
// - choosing another project *in the page* reaches the host as a request,
//   and the page switches only when the host shows it,
// - an app theme change reaches the page as light or dark,
// - a hidden tab suspends the page and a shown one resumes it,
// - a navigation out of the bundle is refused,
// - the tab fills the page's visible height instead of scrolling it,
// - and the first-run and incompatible-page covers are drawn natively.
//
// Window-backed because all of it needs a live web content process in a
// window; the logic underneath is in the headless `StackLookoutSelfTest` and
// `StackLookoutCollectorSelfTest`.
//
// Run with:
//   swift build && FM_RUN_STACK_LOOKOUT_VIEW_TESTS=1 .build/debug/GrandLine; echo $?
//
// GL-27: compiled into debug builds only.
#if FM_SELFTESTS

import AppKit
import WebKit

enum StackLookoutViewSelfTest {

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }
        let savedTheme = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(savedTheme) }
        let settings = StackLookoutSettings.shared
        _ = StackLookoutFixtures.cleanDefaults()
        settings.replaceProjects([])
        settings.hintDismissed = false
        guard let checkout = try? StackLookoutFixtures.makeCheckout(),
              let newer = try? StackLookoutFixtures.makeCheckout({ var o = StackLookoutFixtures.Options()
                  o.bridgeVersion = 2; return o }()) else {
            print("StackLookoutViewSelfTest: FAILED - the fixture checkout could not be written")
            return false
        }
        defer {
            try? FileManager.default.removeItem(at: checkout)
            try? FileManager.default.removeItem(at: newer)
            _ = StackLookoutFixtures.cleanDefaults()
        }
        settings.checkoutPath = checkout.path

        let window = OffScreenProbe.window(width: 1400, height: 900, styleMask: [.titled, .resizable])
        defer { window.close() }
        let tools = ToolsController()
        window.contentView = tools.view
        tools.view.frame = window.contentLayoutRect
        window.orderFront(nil)
        let tab = tools.debugOpenTab(kind: .stackLookout)
        guard let panel = tab.stackLookout else {
            check(false, "a Stack Lookout tab has a Stack Lookout panel")
            return false
        }
        pump(until: { panel.session.page.isReady && panel.session.cover == .none })
        check(panel.session.page.isReady, "the page loaded from the checkout and answered ready")
        check(panel.webView.url?.path.hasSuffix("/dist/ui/index.html") == true,
              "the page is the checkout's dist/ui/index.html, got \(panel.webView.url?.path ?? "nothing")")
        check(panel.debugCoverTitle == nil, "a shown sample has no cover over it")

        checkBridge(panel, check)
        checkTheme(panel, check)
        checkGating(panel, tab: tab, check)
        checkNavigation(panel, check)
        checkFillsViewport(tools, panel: panel, window: window, check)
        checkCovers(panel, settings: settings, newer: newer, check)

        print(ok ? "StackLookoutViewSelfTest: OK" : "StackLookoutViewSelfTest: FAILURES")
        return ok
    }

    // MARK: Helpers

    private static func pump(until condition: () -> Bool, seconds: TimeInterval = 15) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }

    /// Runs `script` in the page and returns its value, pumping the run loop.
    private static func read(_ webView: WKWebView, _ script: String) -> Any? {
        var value: Any?
        var done = false
        webView.evaluateJavaScript(script) { result, _ in value = result; done = true }
        pump(until: { done }, seconds: 5)
        return value
    }

    private static func fakeState(_ webView: WKWebView) -> [String: Any] {
        guard let text = read(webView, "JSON.stringify(window.FakeLookout)") as? String,
              let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return [:] }
        return object
    }

    // MARK: Cases

    private static func checkBridge(_ panel: StackLookoutPanel, _ check: (Bool, String) -> Void) {
        let state = fakeState(panel.webView)
        check(state["ownsTheme"] as? Bool == true, "the host told the page it owns the theme")
        check(read(panel.webView, "document.getElementById('theme-btn').hidden") as? Bool == true,
              "the page's own theme button is hidden")
        let names = (state["projects"] as? [[String: Any]])?.compactMap { $0["name"] as? String }
        check(names == ["Alpha stack", "Beta pipeline"], "the page's dropdown lists the samples, got \(names ?? [])")
        check(state["projectId"] as? String == "sample:alpha", "the first sample is shown")
        check(read(panel.webView, "document.getElementById('title').textContent") as? String == "Alpha stack",
              "the page draws the snapshot it was handed")

        // The captain picks another project in the page's own dropdown.
        _ = read(panel.webView, """
            (function () { var s = document.getElementById('project-select');
              s.value = 'sample:beta'; s.dispatchEvent(new Event('change')); return true; })()
            """)
        pump(until: { (fakeState(panel.webView)["projectId"] as? String) == "sample:beta" }, seconds: 8)
        check(panel.session.selection?.entryID == "sample:beta", "the page's request reached the host")
        check(fakeState(panel.webView)["projectId"] as? String == "sample:beta"
                && read(panel.webView, "document.getElementById('title').textContent") as? String == "Beta pipeline",
              "the dropdown works through the bridge: the host showed the project the page asked for")
        check(panel.debugStatusText.contains("Beta pipeline"), "the status line follows, got \(panel.debugStatusText)")
    }

    private static func checkTheme(_ panel: StackLookoutPanel, _ check: (Bool, String) -> Void) {
        guard let dark = HelmTheme.appTheme(id: "powder"), let light = HelmTheme.appTheme(id: "lavender") else {
            return check(false, "the Powder and Lavender themes exist")
        }
        check(dark.mode == .dark && light.mode == .light, "the fixture themes really differ in mode")
        ThemeManager.shared.setTheme(dark)
        pump(until: { fakeState(panel.webView)["theme"] as? String == "dark" }, seconds: 5)
        check(fakeState(panel.webView)["theme"] as? String == "dark"
                && read(panel.webView, "document.documentElement.getAttribute('data-theme')") as? String == "dark",
              "a dark app theme turns the page dark")
        ThemeManager.shared.setTheme(light)
        pump(until: { fakeState(panel.webView)["theme"] as? String == "light" }, seconds: 5)
        check(fakeState(panel.webView)["theme"] as? String == "light", "a light app theme turns it light again")
    }

    private static func checkGating(_ panel: StackLookoutPanel, tab: ToolInstance, _ check: (Bool, String) -> Void) {
        let before = fakeState(panel.webView)
        let suspends = before["suspends"] as? Int ?? 0
        let resumes = before["resumes"] as? Int ?? 0
        tab.view.isHidden = true
        pump(until: { (fakeState(panel.webView)["suspends"] as? Int ?? 0) > suspends }, seconds: 5)
        check((fakeState(panel.webView)["suspends"] as? Int ?? 0) > suspends, "a hidden tab suspends its page")
        tab.view.isHidden = false
        pump(until: { (fakeState(panel.webView)["resumes"] as? Int ?? 0) > resumes }, seconds: 5)
        check((fakeState(panel.webView)["resumes"] as? Int ?? 0) > resumes, "a shown tab resumes it")
    }

    private static func checkNavigation(_ panel: StackLookoutPanel, _ check: (Bool, String) -> Void) {
        var opened: [URL] = []
        WebNavigationPolicy.openerForTests = { opened.append($0) }
        defer { WebNavigationPolicy.openerForTests = nil }
        let page = panel.webView.url
        _ = read(panel.webView, "window.location.href = 'https://example.com/'; true")
        pump(until: { false }, seconds: 0.6)
        check(panel.webView.url == page, "a navigation out of the page is refused, got \(panel.webView.url?.absoluteString ?? "")")
        check(opened.isEmpty, "a navigation the page tried by itself is not handed to the browser")
        check(panel.session.page.isReady, "the refused navigation left the page running")

        var compiled: WKContentRuleList?
        var finished = false
        StackLookoutWebView.compileRules { compiled = $0; finished = true }
        pump(until: { finished }, seconds: 5)
        check(compiled != nil, "the local-only content rules compile, so the page can be loaded at all")
        let rules = (try? JSONSerialization.jsonObject(with: Data(StackLookoutWebView.contentRules.utf8))) as? [[String: Any]] ?? []
        let first = rules.first.flatMap { ($0["trigger"] as? [String: Any])?["url-filter"] as? String }
        let allowed = rules.dropFirst().compactMap { ($0["trigger"] as? [String: Any])?["url-filter"] as? String }
        check(first == ".*" && Set(allowed) == ["^file:", "^data:", "^about:"],
              "every request is blocked except local files and page-local schemes, got \(first ?? "") \(allowed)")
    }

    private static func checkFillsViewport(_ tools: ToolsController, panel: StackLookoutPanel, window: NSWindow,
                                           _ check: (Bool, String) -> Void) {
        tools.view.layoutSubtreeIfNeeded()
        guard let scroll = tools.debugScrollView, let document = scroll.documentView else {
            return check(false, "the Tools page has its scroll view")
        }
        let visible = scroll.contentView.bounds.height
        check(visible > 400, "the fixture window gives the page real height, got \(visible)")
        check(document.frame.height <= visible + 1,
              "the Stack Lookout tab fills the visible height and the page does not scroll, document \(document.frame.height) vs \(visible)")
        check(panel.card.frame.height > visible - 120,
              "the tab's card takes the page's height, \(panel.card.frame.height) of \(visible)")
        let frameBefore = window.frame
        tools.view.layoutSubtreeIfNeeded()
        check(window.frame == frameBefore, "filling the page never resizes the window (gotcha (13))")
    }

    private static func checkCovers(_ panel: StackLookoutPanel, settings: StackLookoutSettings, newer: URL,
                                    _ check: (Bool, String) -> Void) {
        settings.checkoutPath = nil
        panel.checkCheckout()
        pump(until: { panel.debugCoverTitle == "Point Grand Line at Stack Lookout" }, seconds: 5)
        check(panel.debugCoverTitle == "Point Grand Line at Stack Lookout", "no checkout is the first-run cover")
        check(panel.debugCoverButtons.contains { $0.title.hasPrefix("Choose Stack Lookout Folder") },
              "the first-run cover offers to choose the folder")
        check(!panel.session.page.isReady, "with no checkout no page is running")

        settings.checkoutPath = newer.path
        panel.checkCheckout()
        pump(until: { panel.debugCoverTitle == "The Stack Lookout page did not start" }, seconds: 15)
        check(panel.debugCoverTitle == "The Stack Lookout page did not start",
              "a page on another bridge version is refused with a cover, got \(panel.debugCoverTitle ?? "none")")
        if case .pageFailed(let message) = panel.session.cover {
            check(message.contains("Update Grand Line"), "the cover says which side to update")
        } else { check(false, "a newer page is a page failure, got \(panel.session.cover)") }
    }
}

#endif
