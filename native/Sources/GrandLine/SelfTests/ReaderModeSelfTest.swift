// Grand Line - native macOS app.
//
// F-03 of full review 4: reader mode and highlights.
// Run with `FM_RUN_READER_MODE_TESTS=1 .build/debug/GrandLine`.
//
// Headless, with no network: the extraction script runs in a real off-screen
// `WKWebView` over HTML this suite hands it.
//
// What it pins:
//
//  - **The script reads the article and nothing else**: headings,
//    paragraphs, quotes, lists and code in order, navigation and footers left
//    out, a repeated title dropped.
//  - **No text is said as no text**: a page under the word floor saves the
//    link only (GL-14).
//  - **The queue keeps the text, and keeps highlights across a re-read.**
//  - **A highlight** maps from a selection in the clean page to its block,
//    draws on the page, and goes to the Notebook as a quote with its source.
//  - **Source guards** on the page's wiring.
//  - **The Highlights count comes from memory** (FR5-PF-02 of full review
//    5): the article files are read once, off main, and asking again reads
//    none of them; a saved or removed highlight moves the count; a link
//    that is gone is left out.
//  - **The off-screen load is held to what it needs** (FR5-S-04 of full
//    review 5): no media without a gesture, no script-opened window, no
//    navigation after the first one and its redirects (a script's is
//    refused and the article is still read), at most about 2 MB of text,
//    and with "Keep article text when a link is saved" off, a saved link
//    loads nothing until the person asks.

#if FM_SELFTESTS

import AppKit

enum ReaderModeSelfTest {

    static func run() -> Bool {
        var ok = true
        let cases: [(String, () -> String?)] = [
            ("the script reads the article", test_extractionScript),
            ("blocks from the script's answer", test_blocks),
            ("the queue keeps text and highlights", test_queue),
            ("highlights and the Notebook quote", test_highlights),
            ("the clean page and its selection", test_readerView),
            ("the page's wiring", test_wiring),
            ("the Highlights count comes from memory", test_highlightCountFromMemory),
            ("the off-screen view's settings", test_offScreenConfiguration),
            ("a script cannot navigate the page away", test_scriptNavigationRefused),
            ("an article is capped at about 2 MB", test_textCap),
            ("link-only saving loads nothing", test_linkOnlySaving),
        ]
        for (name, body) in cases {
            if let failure = body() { fail("[reader] \(name): \(failure)", &ok) } else { print("[reader] PASS \(name)") }
        }
        print(ok ? "[reader] ALL PASS" : "[reader] FAILED")
        return ok
    }

    static let paragraph = "For a year our checkout API sat at a p99 of 820 ms, and every fix we tried moved the median instead. The tail was never the database. It was the connection pool waiting on a single slow upstream."
    static let html = """
    <html><head><title>How we cut our p99 latency in half</title></head><body>
    <nav><p>Home Blog About Careers Pricing</p></nav>
    <article>
      <h1>How we cut our p99 latency in half</h1>
      <p>\(paragraph)</p>
      <h2>Sampling the tail</h2>
      <p>We started by tracing only the slowest one percent of requests. Sampling the tail, not the average, showed that 70 percent of slow requests shared one span: a TLS handshake to the payments gateway.</p>
      <blockquote>Keep-alive had been switched off two years earlier to fix a load-balancer bug nobody remembered.</blockquote>
      <ul><li>Turn keep-alive back on</li><li>Watch the pool</li></ul>
      <pre>curl -w '%{time_connect}' https://payments.example.test</pre>
    </article>
    <footer><p>Copyright 2026 Example Inc. All rights reserved.</p></footer>
    </body></html>
    """

    static func article(_ blocks: [ReaderArticle.Block], highlights: [ReaderArticle.Highlight] = []) -> ReaderArticle {
        ReaderArticle(linkID: "link-1", url: "https://blog.example.dev/p99", title: "How we cut our p99 latency in half",
                      site: "blog.example.dev", byline: nil, savedAt: Date(timeIntervalSince1970: 1_795_000_000),
                      state: .saved, blocks: blocks, highlights: highlights)
    }

    static func test_extractionScript() -> String? {
        let extractor = ReaderArticleExtractor()
        var json: String?
        var finished = false
        extractor.extract(html: html, baseURL: URL(string: "https://blog.example.dev/")) { json = $0; finished = true }
        let deadline = Date().addingTimeInterval(15)
        while !finished, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        guard let json else { return "the script answered nothing" }
        let blocks = ReaderExtraction.blocks(fromJSON: json, title: "How we cut our p99 latency in half")
        let kinds = blocks.map(\.kind)
        guard kinds == [.paragraph, .heading, .paragraph, .quote, .item, .item, .code] else { return "kinds \(kinds) from \(json)" }
        guard blocks.first?.text == paragraph else { return "the first paragraph is \(blocks.first?.text ?? "nil")" }
        guard !blocks.contains(where: { $0.text.contains("Careers") || $0.text.contains("Copyright") }) else {
            return "navigation or the footer was read as the article"
        }
        return ReaderExtraction.hasArticle(blocks) ? nil : "a real article fell under the word floor"
    }

    // MARK: FR5-S-04

    /// Runs the extractor over `html` and answers its JSON, or nil.
    static func extract(_ extractor: ReaderArticleExtractor, html: String, seconds: TimeInterval = 15) -> String?? {
        var json: String?
        var finished = false
        extractor.extract(html: html, baseURL: URL(string: "https://blog.example.dev/")) { json = $0; finished = true }
        let deadline = Date().addingTimeInterval(seconds)
        while !finished, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        return finished ? .some(json) : .none
    }

    static func test_offScreenConfiguration() -> String? {
        let configuration = ReaderArticleExtractor.configuration()
        guard configuration.mediaTypesRequiringUserActionForPlayback == .all else {
            return "media may play without a gesture: \(configuration.mediaTypesRequiringUserActionForPlayback)"
        }
        guard !configuration.preferences.javaScriptCanOpenWindowsAutomatically else { return "a script may open a window" }
        guard !configuration.websiteDataStore.isPersistent else { return "the store keeps what the page leaves behind" }
        // The extractor really uses it.
        let extractor = ReaderArticleExtractor()
        extractor.extract(html: "<p>x</p>", baseURL: nil) { _ in }
        defer { extractor.cancel() }
        guard let live = extractor.debugConfiguration, live.mediaTypesRequiringUserActionForPlayback == .all,
              !live.preferences.javaScriptCanOpenWindowsAutomatically else {
            return "the extractor's web view is not built from the locked-down configuration"
        }
        // The navigation rule: the first one and its redirects, nothing after,
        // no frame and no new window.
        guard ReaderArticleExtractor.allowsNavigation(isMainFrame: true, committed: false),
              !ReaderArticleExtractor.allowsNavigation(isMainFrame: true, committed: true),
              !ReaderArticleExtractor.allowsNavigation(isMainFrame: false, committed: false),
              !ReaderArticleExtractor.allowsNavigation(isMainFrame: nil, committed: false) else {
            return "the navigation rule is wrong"
        }
        return nil
    }

    /// The report's case: the page's own script starts a navigation. Before
    /// the fix any navigation of type `.other` was allowed, which is what a
    /// script's `location` change is, so the page was replaced before it was
    /// read.
    static func test_scriptNavigationRefused() -> String? {
        let hijack = html.replacingOccurrences(of: "</body>", with: """
        <iframe src="about:blank#frame"></iframe>
        <script>
          window.open('about:blank#popup');
          setTimeout(function() { window.location.href = 'about:blank#gone'; }, 30);
        </script>
        </body>
        """)
        let extractor = ReaderArticleExtractor()
        guard let answer = extract(extractor, html: hijack) else { return "the read never finished" }
        guard extractor.debugRefusedNavigations >= 2 else {
            return "only \(extractor.debugRefusedNavigations) navigations were refused; the frame and the script's should be"
        }
        guard let json = answer else { return "the read was abandoned when a navigation was refused" }
        let blocks = ReaderExtraction.blocks(fromJSON: json, title: "How we cut our p99 latency in half")
        return blocks.first?.text == paragraph && ReaderExtraction.hasArticle(blocks)
            ? nil : "the article was not read from the page it loaded: \(json.prefix(200))"
    }

    static func test_textCap() -> String? {
        let cap = ReaderExtraction.maximumTextLength
        guard cap == 2_000_000 else { return "the cap is \(cap) characters, not about 2 MB" }
        // What the Swift side keeps, whatever the script answered.
        let big = String(repeating: "a", count: 900_000)
        let json = "{\"title\":\"T\",\"blocks\":[" + (0..<3).map { "{\"k\":\"paragraph\",\"t\":\"\($0)\(big)\"}" }
            .joined(separator: ",") + "]}"
        let blocks = ReaderExtraction.blocks(fromJSON: json, title: "T")
        let total = blocks.reduce(0) { $0 + $1.text.count }
        guard total == cap, blocks.count == 3 else { return "kept \(total) characters in \(blocks.count) blocks" }
        let huge = "{\"blocks\":[{\"k\":\"paragraph\",\"t\":\"" + String(repeating: "b", count: ReaderExtraction.maximumAnswerBytes) + "\"}]}"
        guard ReaderExtraction.blocks(fromJSON: huge, title: "T").isEmpty else { return "an oversized answer was read" }
        // What the script itself returns from a page with more than that.
        let word = "lorem "
        let paragraphs = (0..<3).map { "<p>\($0) " + String(repeating: word, count: 150_000) + "</p>" }.joined()
        let page = "<html><head><title>Long</title></head><body><article>\(paragraphs)</article></body></html>"
        guard let answer = extract(ReaderArticleExtractor(), html: page, seconds: 30), let script = answer else {
            return "the script answered nothing for a long page"
        }
        let read = ReaderExtraction.blocks(fromJSON: script, title: "Long").reduce(0) { $0 + $1.text.count }
        guard read > 1_000_000, read <= cap, script.utf8.count < cap + 10_000 else {
            return "the script returned \(script.utf8.count) bytes and \(read) characters for a 2.7 MB page"
        }
        return nil
    }

    static func test_linkOnlySaving() -> String? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("reader-off-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let saved = AppSettings.shared.readerKeepsArticleText
        defer { AppSettings.shared.readerKeepsArticleText = saved }
        AppSettings.shared.readerKeepsArticleText = true

        // The Settings switch, through its own press.
        // Bare stores: the redirect block in SelfTestDispatch points them at
        // scratch paths, and this case reads none of them.
        let settings = SettingsController(hostStore: HostStore(), keyStore: SSHKeyStore(), snippetStore: SnippetStore(),
                                          dictationStore: DictationStore())
        _ = settings.buildReadingListSection()
        guard let toggle = settings.readerKeepsTextToggle, toggle.isOn else { return "the switch is missing or starts off" }
        _ = toggle.accessibilityPerformPress()
        guard !AppSettings.shared.readerKeepsArticleText else { return "turning the switch off did not reach the setting" }

        // Off: saving a link fetches nothing, and Try again still does.
        let queue = ReaderArticleQueue(store: ReaderArticleStore(directory: dir))
        var fetched: [URL] = []
        queue.fetch = { url, done in fetched.append(url); DispatchQueue.main.async { done(nil) } }
        let link = ReadingLink(id: "link-off", url: "https://blog.example.dev/p99", title: "", summary: "", aiSummary: "",
                               tags: [], addedAt: Date(), readAt: nil, metadataState: .pending)
        queue.enqueue(link)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        guard fetched.isEmpty, !queue.isWorking else { return "with the switch off, saving a link loaded its page" }
        queue.enqueue(link, force: true)
        let deadline = Date().addingTimeInterval(3)
        while fetched.isEmpty, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        guard fetched.count == 1 else { return "Try again did not fetch with the switch off" }
        // On again: a saved link is read as before.
        _ = toggle.accessibilityPerformPress()
        guard AppSettings.shared.readerKeepsArticleText else { return "turning the switch back on did not reach the setting" }
        fetched.removeAll()
        var other = link
        other.id = "link-on"
        queue.enqueue(other)
        let deadline2 = Date().addingTimeInterval(3)
        while fetched.isEmpty, Date() < deadline2 { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return fetched.count == 1 ? nil : "with the switch on, a saved link was not read"
    }

    static func test_blocks() -> String? {
        let json = #"{"title":"T","byline":"Priya Raman","blocks":[{"k":"heading","t":"T"},{"k":"paragraph","t":"one"},{"k":"paragraph","t":"one"},{"k":"bogus","t":"x"}]}"#
        let blocks = ReaderExtraction.blocks(fromJSON: json, title: "T")
        guard blocks == [.init(kind: .paragraph, text: "one")] else { return "blocks \(blocks)" }
        guard ReaderExtraction.byline(fromJSON: json) == "Priya Raman" else { return "byline" }
        return ReaderExtraction.hasArticle(blocks) ? "four words passed the floor" : nil
    }

    static func test_queue() -> String? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("reader-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let queue = ReaderArticleQueue(store: ReaderArticleStore(directory: dir))
        var answers: [String?] = [
            #"{"title":"x","blocks":[{"k":"paragraph","t":"\#(String(repeating: "word ", count: 80))"}]}"#,
            nil,
        ]
        queue.fetch = { _, done in let answer = answers.removeFirst(); DispatchQueue.main.async { done(answer) } }
        var saved: [String] = []
        queue.onSaved = { saved.append($0) }
        func link(_ id: String, _ url: String) -> ReadingLink {
            ReadingLink(id: id, url: url, title: "", summary: "", aiSummary: "", tags: [], addedAt: Date(),
                        readAt: nil, metadataState: .pending)
        }
        let good = link("link-good", "https://blog.example.dev/p99")
        let bad = link("link-bad", "https://spa.example.dev/")
        queue.enqueue(good)
        queue.enqueue(bad)
        let deadline = Date().addingTimeInterval(3)
        while saved.count < 2, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        guard queue.store.article(id: "link-good")?.state == .saved else { return "the good page was not saved" }
        guard let noText = queue.store.article(id: "link-bad"), noText.state == .noText, noText.blocks.isEmpty else {
            return "a page with no text was not said as such"
        }
        // A re-read keeps the highlights.
        var withHighlight = queue.store.article(id: "link-good")!
        withHighlight.highlights = [ReaderHighlights.make(article: withHighlight, block: 0, range: NSRange(location: 0, length: 4))!]
        queue.store.save(withHighlight)
        answers = [#"{"title":"x","blocks":[{"k":"paragraph","t":"\#(String(repeating: "word ", count: 80))"}]}"#]
        saved.removeAll()
        queue.enqueue(good, force: true)
        let deadline2 = Date().addingTimeInterval(3)
        while saved.isEmpty, Date() < deadline2 { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return queue.store.article(id: "link-good")?.highlights.count == 1 ? nil : "a re-read lost the highlights"
    }

    /// FR5-PF-02. Before the fix every ask listed the folder and decoded
    /// every article, on the main thread, and the sidebar asks on every
    /// rebuild.
    static func test_highlightCountFromMemory() -> String? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("reader-count-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        func article(_ id: String, highlights: Int) -> ReaderArticle {
            ReaderArticle(linkID: id, url: "https://example.test/\(id)", title: id, site: "example.test", byline: nil,
                          savedAt: Date(), state: .saved,
                          blocks: [.init(kind: .paragraph, text: String(repeating: "A long article body. ", count: 400))],
                          highlights: (0..<highlights).map {
                              .init(id: "\(id)-h\($0)", block: 0, start: 0, length: 6, text: "A long",
                                    createdAt: Date(), sentToPageID: nil)
                          })
        }
        let writer = ReaderArticleStore(directory: dir)
        for (id, n) in [("link-a", 2), ("link-b", 1), ("link-c", 0), ("link-d", 0), ("orphan", 4)] {
            writer.save(article(id, highlights: n))
        }
        let live: Set<String> = ["link-a", "link-b", "link-c", "link-d", "link-new"]
        // A fresh store, as at launch.
        let store = ReaderArticleStore(directory: dir)
        guard store.highlightCount(of: live) == nil else { return "the count was known before anything was read (GL-14)" }
        var warm = false
        store.warmHighlightCounts { warm = true }
        let deadline = Date().addingTimeInterval(5)
        while !warm, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        guard warm else { return "the counts never arrived" }
        guard store.debugWarmedOffMain else { return "the article files were read on the main thread" }
        guard store.highlightCount(of: live) == 3 else {
            return "the count is \(String(describing: store.highlightCount(of: live))), want 3 (the orphan's 4 left out)"
        }
        let readsAfterWarm = store.debugArticleReads
        guard readsAfterWarm == 5 else { return "fixture: the one scan read \(readsAfterWarm) files, want 5" }
        // Fifty sidebar rebuilds' worth of asking.
        for _ in 0..<50 { _ = store.highlightCount(of: live) }
        guard store.debugArticleReads == readsAfterWarm else {
            return "asking 50 times read \(store.debugArticleReads - readsAfterWarm) article files"
        }
        // A highlight added, a new article with one, and an article removed.
        store.save(article("link-c", highlights: 1))
        store.save(article("link-new", highlights: 2))
        store.remove(id: "link-a")
        guard store.highlightCount(of: live) == 4 else {
            return "after add, new and remove the count is \(String(describing: store.highlightCount(of: live))), want 4"
        }
        // A second warm is free.
        var again = false
        store.warmHighlightCounts { again = true }
        let deadline2 = Date().addingTimeInterval(2)
        while !again, Date() < deadline2 { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        guard again, store.debugArticleReads == readsAfterWarm else { return "a second warm read the files again" }
        // A save while the one scan is running is not lost to it.
        let racing = ReaderArticleStore(directory: dir)
        var done = false
        racing.warmHighlightCounts { done = true }
        racing.save(article("link-d", highlights: 3))
        let deadline3 = Date().addingTimeInterval(5)
        while !done, Date() < deadline3 { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        return racing.highlightCount(of: live) == 7 ? nil
            : "a save during the scan was lost: \(String(describing: racing.highlightCount(of: live))), want 7"
    }

    static func test_highlights() -> String? {
        let a = article([.init(kind: .paragraph, text: paragraph)])
        guard ReaderHighlights.make(article: a, block: 3, range: NSRange(location: 0, length: 3)) == nil else { return "an out-of-range block made a highlight" }
        guard let h = ReaderHighlights.make(article: a, block: 0, range: NSRange(location: 51, length: 40)) else { return "no highlight" }
        guard h.text == "and every fix we tried moved the median" else { return "highlight text \(h.text.debugDescription)" }
        let quote = ReaderHighlights.notebookQuote(h, article: a)
        guard quote.hasPrefix("> and every fix"), quote.contains("From [How we cut our p99 latency in half](https://blog.example.dev/p99) \u{00B7} blog.example.dev") else {
            return "the quote reads \(quote)"
        }
        return nil
    }

    static func test_readerView() -> String? {
        let blocks: [ReaderArticle.Block] = [.init(kind: .paragraph, text: "First paragraph here."),
                                             .init(kind: .heading, text: "A heading"),
                                             .init(kind: .paragraph, text: paragraph)]
        let existing = ReaderArticle.Highlight(id: "h1", block: 2, start: 0, length: 9, text: "For a yea", createdAt: Date(), sentToPageID: nil)
        let view = ReadingListReaderView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        view.show(article(blocks, highlights: [existing]), theme: ThemeManager.shared.theme)
        view.layoutSubtreeIfNeeded()
        guard view.debugText.contains("A heading"), view.blockOffsets.count == 3 else { return "text \(view.debugText)" }
        guard view.debugHighlightedRanges() == [NSRange(location: view.blockOffsets[2], length: 9)] else {
            return "the existing highlight is drawn at \(view.debugHighlightedRanges()), offsets \(view.blockOffsets)"
        }
        var picked: (Int, NSRange)?
        view.onHighlight = { picked = ($0, $1) }
        view.debugSelect(NSRange(location: view.blockOffsets[2] + 10, length: 8))
        guard view.debugSelectionBarShown else { return "a selection did not show the bar" }
        view.debugPressHighlight()
        guard let (block, range) = picked, block == 2, range == NSRange(location: 10, length: 8) else {
            return "Highlight reported \(String(describing: picked))"
        }
        view.show(ReaderArticle(linkID: "x", url: "u", title: "t", site: "s", byline: nil, savedAt: Date(),
                                state: .noText, blocks: [], highlights: []), theme: ThemeManager.shared.theme)
        return view.debugShowsNoText ? nil : "a page with no text did not say so"
    }

    static func test_wiring() -> String? {
        guard let dir = SelfTestSources.appSourceDirectory() else { print("[reader] SKIP guard"); return nil }
        let text = (try? String(contentsOf: dir.appendingPathComponent("ReadingListController.swift"), encoding: .utf8)) ?? ""
        guard text.contains("if let link = self.store.link(id: id) { self.articles.enqueue(link) }") else {
            return "a saved link no longer keeps its text"
        }
        guard text.contains("let article = articles.store.article(id: id)"), text.contains("readerCard.addSubview(readerView)") else {
            return "opening a link no longer shows the saved text"
        }
        return nil
    }
}

#endif
