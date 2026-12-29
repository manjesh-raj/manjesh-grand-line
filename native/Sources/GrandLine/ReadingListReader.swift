// Grand Line - native macOS app.
//
// F-03 of full review 4: reader mode and highlights.
//
// When a link is saved, its article's text is kept: the page is loaded once
// in a non-persistent, off-screen `WKWebView` (the same isolation the
// reader's own web view has, S13), and a small script reads the article's
// headings, paragraphs, quotes, lists and code out of it. The text is shown
// as a clean page inside the app, passages can be highlighted, and a
// highlight goes to a Notebook page as a quote with its source link.
//
// **Where it is kept.** On this Mac only (`reading-list-articles/<id>.json`
// under the data folder), as the mock-up's "text and highlights saved on
// this machine" says. The link itself stays in the synced reading list; the
// article text can always be read again from the page.
//
// **A page with no text.** A page that builds its text with scripts after
// it loads, or that refuses a non-browser, leaves nothing to keep. The link
// is still saved, and the reader says only the link was saved, with Try
// again and Open the original (GL-14: never an empty article passed off as
// one).
//
// **What the off-screen load may do** (FR5-S-04 of full review 5). A link
// can arrive from the Services menu, the capture panel or a Shortcut, so
// this is a fetch of a page nobody opened. The web view therefore plays no
// media without a gesture (there is none), opens no window from a script,
// follows only its first navigation and that navigation's redirects (no
// script-started navigation, no frame), and keeps at most
// `ReaderExtraction.maximumTextLength` characters of text. The reading
// script runs in its own content world, so the page cannot replace what it
// calls. "Keep article text when a link is saved" in Settings turns the
// whole fetch off; Try again in the reader is then the only thing that
// starts one.

import AppKit
import WebKit

// MARK: - The article

struct ReaderArticle: Codable, Equatable {

    struct Block: Codable, Equatable {
        enum Kind: String, Codable { case heading, paragraph, quote, item, code }
        var kind: Kind
        var text: String
    }

    struct Highlight: Codable, Equatable, Identifiable {
        var id: String
        var block: Int
        var start: Int
        var length: Int
        var text: String
        var createdAt: Date
        /// The Notebook page it was sent to, if any.
        var sentToPageID: String?
    }

    enum State: String, Codable { case saved, noText }

    var linkID: String
    var url: String
    var title: String
    var site: String
    var byline: String?
    var savedAt: Date
    var state: State
    var blocks: [Block]
    var highlights: [Highlight]

    var wordCount: Int { blocks.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count } }

    /// Reading time at 220 words a minute, never under one minute.
    var minutes: Int { max(1, Int((Double(wordCount) / 220).rounded())) }

    /// "blog.example.dev · 18 November 2026 · 9 min read".
    var metaLine: String {
        return [site, byline, ShiftDateFormatting.shortDate(savedAt, year: true), "\(minutes) min read"].compactMap { $0 }.joined(separator: " \u{00B7} ")
    }
}

/// The JSON the extraction script answers with, and how it becomes blocks.
enum ReaderExtraction {

    /// A page with less than this much text is a page with no article.
    static let minimumWords = 60

    /// FR5-S-04: the most article text kept, in characters (about 2 MB).
    /// The script stops reading there, and `blocks(fromJSON:)` holds the
    /// line whatever the script returned.
    static let maximumTextLength = 2_000_000

    /// FR5-S-04: an answer longer than this, in UTF-8 bytes, is not read at
    /// all. Room for the full text in three-byte characters plus the JSON
    /// around it; anything bigger did not come from the script as written.
    static let maximumAnswerBytes = 16_000_000

    /// Runs inside the page. Prefers `<article>`, then `<main>`, then the
    /// element holding the most paragraph text, and reads its blocks in
    /// order, skipping navigation, asides, forms and anything hidden.
    static let script = """
    (function() {
      function visible(el) { var s = window.getComputedStyle(el); return s && s.display !== 'none' && s.visibility !== 'hidden'; }
      var skip = 'nav,aside,footer,header,form,script,style,noscript,figure figcaption,[role=navigation],[aria-hidden=true]';
      function textOf(el) { return (el.innerText || el.textContent || '').replace(/\\s+/g, ' ').trim(); }
      var root = document.querySelector('article') || document.querySelector('main') || document.querySelector('[role=main]');
      if (!root) {
        var best = null, bestLen = 0;
        document.querySelectorAll('div,section').forEach(function(d) {
          var len = 0; d.querySelectorAll(':scope > p').forEach(function(p) { len += textOf(p).length; });
          if (len > bestLen) { bestLen = len; best = d; }
        });
        root = best || document.body;
      }
      var blocks = [], total = 0, cap = \(maximumTextLength);
      root.querySelectorAll('h1,h2,h3,h4,p,blockquote,li,pre').forEach(function(el) {
        if (total >= cap) return;
        if (el.closest(skip) || !visible(el)) return;
        if (el.tagName === 'P' && el.closest('blockquote,li')) return;
        var t = el.tagName === 'PRE' ? (el.innerText || '').trim() : textOf(el);
        if (!t) return;
        var k = /^H[1-4]$/.test(el.tagName) ? 'heading' : el.tagName === 'BLOCKQUOTE' ? 'quote'
              : el.tagName === 'LI' ? 'item' : el.tagName === 'PRE' ? 'code' : 'paragraph';
        if (t.length > cap - total) t = t.slice(0, cap - total);
        total += t.length;
        blocks.push({k: k, t: t});
      });
      var byline = document.querySelector('[rel=author],.byline,.author,meta[name=author]');
      return JSON.stringify({title: document.title || '', byline: byline ? (byline.content || textOf(byline)) : '', blocks: blocks});
    })();
    """

    /// Blocks from the script's JSON. The first heading is dropped when it
    /// repeats the title, and a run of identical blocks is kept once. At
    /// most `maximumTextLength` characters in all (FR5-S-04): the block that
    /// crosses it is cut there and the rest are dropped.
    static func blocks(fromJSON json: String, title: String) -> [ReaderArticle.Block] {
        guard json.utf8.count <= maximumAnswerBytes, let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = object["blocks"] as? [[String: Any]] else { return [] }
        var out: [ReaderArticle.Block] = []
        var total = 0
        for entry in raw {
            guard total < maximumTextLength else { break }
            guard let k = entry["k"] as? String, let t = entry["t"] as? String,
                  let kind = ReaderArticle.Block.Kind(rawValue: k) else { continue }
            var text = t.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, out.last?.text != text else { continue }
            if out.isEmpty, kind == .heading, text.caseInsensitiveCompare(title) == .orderedSame { continue }
            if text.count > maximumTextLength - total { text = String(text.prefix(maximumTextLength - total)) }
            total += text.count
            out.append(.init(kind: kind, text: text))
        }
        return out
    }

    static func byline(fromJSON json: String) -> String? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let byline = (object["byline"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !byline.isEmpty, byline.count < 80 else { return nil }
        return byline
    }

    static func hasArticle(_ blocks: [ReaderArticle.Block]) -> Bool {
        blocks.reduce(0) { $0 + $1.text.split(whereSeparator: \.isWhitespace).count } >= minimumWords
    }
}

// MARK: - The store

/// One JSON file per article under the data folder, on this Mac only.
///
/// **The Highlights count** (FR5-PF-02 of full review 5) is kept in memory,
/// per article, rather than read from the files each time it is asked for.
/// The sidebar asks on every rebuild - after each metadata fetch, delete and
/// tag change - and an article file holds the article's whole text, so a few
/// hundred saved articles meant a few hundred reads and decodes on the main
/// thread per rebuild. The count is filled once by `warmHighlightCounts`,
/// off the main thread, and then kept in step by `save` and `remove`, the
/// only two ways a highlight is added or removed. Until it is filled the
/// count is unknown (`nil`), never zero (GL-14).
///
/// `@unchecked Sendable` because the one scan runs on a background queue:
/// `directory` never changes, and every other stored property is read and
/// written only under `countLock`.
final class ReaderArticleStore: @unchecked Sendable {

    static let directoryVariable = "FM_READER_ARTICLES_DIR"
    let directory: URL

    /// Highlights per article id, or nil until the first scan finishes.
    /// `edits` holds what `save`/`remove` changed while that scan ran, so a
    /// file the scan read before it changed does not win. Both are guarded
    /// by `countLock`: the scan runs off main and the edits on main (GL-28).
    private let countLock = NSLock()
    private var counts: [String: Int]?
    private var edits: [String: Int] = [:]
    private var warming = false
    private var whenWarm: [() -> Void] = []

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else if let env = ProcessInfo.processInfo.environment[Self.directoryVariable], !env.isEmpty {
            self.directory = URL(fileURLWithPath: env, isDirectory: true)
        } else {
            self.directory = AppPaths.dataRoot().appendingPathComponent("reading-list-articles", isDirectory: true)
        }
    }

    private func url(for id: String) -> URL? {
        guard id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return nil }
        return directory.appendingPathComponent("\(id).json")
    }

    func article(id: String) -> ReaderArticle? {
        #if FM_SELFTESTS
        countLock.withLock { articleReads += 1 }
        #endif
        guard let url = url(for: id), let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ReaderArticle.self, from: data)
    }

    func save(_ article: ReaderArticle) {
        guard let url = url(for: article.linkID) else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys]
            try AtomicWrite.data(encoder.encode(article), to: url)
            noteHighlights(article.highlights.count, for: article.linkID)
        } catch {
            PersistenceFailureReporter.report(what: "the saved article text", path: url.path, error: error)
        }
    }

    func remove(id: String) {
        guard let url = url(for: id) else { return }
        try? FileManager.default.removeItem(at: url)
        noteHighlights(0, for: id)
    }

    /// FR5-O-02: Settings' "Clear saved article text". Every article loses
    /// its text. Its highlights stay, because they are the part someone made
    /// by hand, and an article with none is removed outright. The state stays
    /// `.saved`, so the reader can tell "cleared" from "the page had no
    /// text", and Try again reads the page once more. A file that does not
    /// decode is left alone (GL-01). Returns how many articles lost text.
    @discardableResult
    func clearSavedText() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var cleared = 0
        for file in files where file.pathExtension == "json" {
            let id = file.deletingPathExtension().lastPathComponent
            guard var article = article(id: id) else { continue }
            if article.highlights.isEmpty {
                remove(id: id)
                cleared += 1
            } else if !article.blocks.isEmpty {
                article.blocks = []
                save(article)
                cleared += 1
            }
        }
        return cleared
    }

    private func noteHighlights(_ count: Int, for id: String) {
        countLock.withLock {
            counts?[id] = count
            if warming { edits[id] = count }
        }
    }

    /// Every highlight across the saved articles of `linkIDs`, newest first.
    /// An article whose link is gone (deleted here, or on another Mac and
    /// synced) is left out, so its highlights do not outlive it (FR5-B-03).
    func allHighlights(of linkIDs: Set<String>) -> [(article: ReaderArticle, highlight: ReaderArticle.Highlight)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .filter { linkIDs.contains($0) }
            .compactMap { article(id: $0) }
            .flatMap { a in a.highlights.map { (a, $0) } }
            .sorted { $0.highlight.createdAt > $1.highlight.createdAt }
    }

    /// FR5-PF-02: the highlights across the saved articles of `linkIDs`,
    /// from memory. Nil until `warmHighlightCounts` has filled the counts
    /// once, so the caller shows nothing rather than a zero it never read.
    func highlightCount(of linkIDs: Set<String>) -> Int? {
        countLock.withLock {
            counts.map { counts in linkIDs.reduce(0) { $0 + (counts[$1] ?? 0) } }
        }
    }

    /// Fills the counts from the files, once, on a background queue, and
    /// calls `completion` on main when they are in. A second call while the
    /// first runs waits for it; a call after it finished answers at once.
    func warmHighlightCounts(completion: @escaping () -> Void = {}) {
        // Handed over on main and only ever called back there, the same
        // convention as FR5-P-05's: `nonisolated(unsafe)` says so for a
        // closure that is not `Sendable`.
        nonisolated(unsafe) let completion = completion
        let start: Bool = countLock.withLock {
            if counts != nil { return false }
            whenWarm.append(completion)
            if warming { return false }
            warming = true
            edits = [:]
            return true
        }
        guard start else {
            if highlightCount(of: []) != nil { DispatchQueue.main.async { completion() } }
            return
        }
        DispatchQueue.global(qos: .utility).async { [self] in
            #if FM_SELFTESTS
            countLock.withLock { warmedOffMain = !Thread.isMainThread }
            #endif
            let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            var scanned: [String: Int] = [:]
            for file in files where file.pathExtension == "json" {
                let id = file.deletingPathExtension().lastPathComponent
                if let article = article(id: id) { scanned[id] = article.highlights.count }
            }
            nonisolated(unsafe) let waiting: [() -> Void] = countLock.withLock {
                counts = scanned.merging(edits) { _, edited in edited }
                edits = [:]
                warming = false
                defer { whenWarm = [] }
                return whenWarm
            }
            DispatchQueue.main.async { waiting.forEach { $0() } }
        }
    }

    #if FM_SELFTESTS
    private var articleReads = 0
    private var warmedOffMain = false
    /// How many times an article file was read, for FR5-PF-02's check that
    /// a sidebar rebuild reads none.
    var debugArticleReads: Int { countLock.withLock { articleReads } }
    /// Whether the one scan ran off the main thread.
    var debugWarmedOffMain: Bool { countLock.withLock { warmedOffMain } }
    #endif
}

// MARK: - Highlights

enum ReaderHighlights {

    /// A highlight from a selection inside one block, or nil for an empty or
    /// out-of-range one.
    static func make(article: ReaderArticle, block: Int, range: NSRange, now: Date = Date()) -> ReaderArticle.Highlight? {
        guard article.blocks.indices.contains(block) else { return nil }
        let text = article.blocks[block].text as NSString
        guard range.location >= 0, range.length > 0, NSMaxRange(range) <= text.length else { return nil }
        let picked = text.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !picked.isEmpty else { return nil }
        return .init(id: UUID().uuidString.lowercased(), block: block, start: range.location, length: range.length,
                     text: picked, createdAt: now, sentToPageID: nil)
    }

    /// The quote a Notebook page gets: the passage, then where it came from.
    static func notebookQuote(_ highlight: ReaderArticle.Highlight, article: ReaderArticle, now: Date = Date()) -> String {
        let quote = highlight.text.components(separatedBy: "\n").map { "> \($0)" }.joined(separator: "\n")
        let saved = ShiftDateFormatting.shortDate(article.savedAt)
        let highlighted = ShiftDateFormatting.shortDate(highlight.createdAt)
        return "\(quote)\n>\n> From [\(article.title)](\(article.url)) \u{00B7} \(article.site) \u{00B7} saved \(saved) \u{00B7} highlighted \(highlighted)\n"
    }
}

// MARK: - Fetching the text

/// Loads a page off screen and reads its article out of it. One page at a
/// time; each load is bounded.
final class ReaderArticleExtractor: NSObject, WKNavigationDelegate {

    static let timeout: TimeInterval = 20

    private var webView: WKWebView?
    private var completion: ((String?) -> Void)?
    private var timer: Timer?
    /// FR5-S-04: the first navigation has committed, so any later one was
    /// started by the page and is refused.
    private var committed = false

    #if FM_SELFTESTS
    /// How many navigations were refused, for FR5-S-04's check.
    private(set) var debugRefusedNavigations = 0
    var debugConfiguration: WKWebViewConfiguration? { webView?.configuration }
    #endif

    /// FR5-S-04: only the first navigation and its redirects. A redirect
    /// arrives before anything has committed; once the page is in, a new
    /// main-frame navigation can only come from the page itself (a script,
    /// a meta refresh). A frame, or a request for a new window, is refused
    /// too: the article is read from the page's own document.
    static func allowsNavigation(isMainFrame: Bool?, committed: Bool) -> Bool {
        isMainFrame == true && !committed
    }

    /// FR5-S-04: the off-screen view's settings. No media without a user
    /// gesture, which an off-screen page never gets, no window opened from a
    /// script, and nothing kept after it goes (a non-persistent store, S13).
    static func configuration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        return configuration
    }

    /// FR5-P-05: as a `WKNavigationDelegate` this class is main-actor
    /// isolated. Its init touches nothing, so it is `nonisolated`, and a
    /// queue that is not main-actor isolated can still hold one.
    nonisolated override init() {
        super.init()
    }

    /// Answers the script's JSON, or nil when the page did not load.
    func extract(url: URL, completion: @escaping (String?) -> Void) {
        guard NetworkGate.allowsOutOfProcessLoad(url) else { completion(nil); return }
        start(completion: completion) { $0.load(URLRequest(url: url, timeoutInterval: Self.timeout)) }
    }

    /// The same read over HTML in hand - what a self-test drives.
    func extract(html: String, baseURL: URL?, completion: @escaping (String?) -> Void) {
        start(completion: completion) { $0.loadHTMLString(html, baseURL: baseURL) }
    }

    private func start(completion: @escaping (String?) -> Void, load: (WKWebView) -> Void) {
        cancel()
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 768), configuration: Self.configuration())
        webView.navigationDelegate = self
        self.webView = webView
        self.completion = completion
        // The main run loop fires it, so it is on the main actor (FR5-P-05).
        let timer = Timer(timeInterval: Self.timeout, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish(nil) }
        }
        // Audit 3.4: a give-up deadline can be a second late.
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        load(webView)
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
        completion = nil
        committed = false
    }

    private func finish(_ json: String?) {
        let done = completion
        cancel()
        done?(json)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // A moment for scripts that fill the page in on load.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self, weak webView] in
            guard let self, let webView, webView === self.webView else { return }
            // FR5-S-04: in a world of its own, so the page's scripts cannot
            // replace `JSON.stringify` or `querySelectorAll` under it.
            webView.evaluateJavaScript(ReaderExtraction.script, in: nil, in: .defaultClient) { result in
                self.finish(try? result.get() as? String)
            }
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard webView === self.webView else { return }
        committed = true
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(nil) }
    /// A provisional navigation that fails after the page committed is one
    /// this view refused (FR5-S-04), not the page failing to load.
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard !committed else { return }
        finish(nil)
    }

    /// Only the first navigation and its redirects (FR5-S-04); nothing
    /// opens elsewhere. Subresources (images, scripts, styles) are not
    /// navigations and are not asked about here.
    ///
    /// The async form, not the completion-handler one (FR5-P-05): the SDKs
    /// declare that handler with different attributes, so the plain spelling
    /// only nearly matches the requirement under strict concurrency, the
    /// same split `TLSExpiryProbe`'s challenge method avoids.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let allowed = webView === self.webView
            && Self.allowsNavigation(isMainFrame: navigationAction.targetFrame?.isMainFrame, committed: committed)
        #if FM_SELFTESTS
        if !allowed { debugRefusedNavigations += 1 }
        #endif
        return allowed ? .allow : .cancel
    }
}

/// Keeps the article text for saved links, one at a time.
final class ReaderArticleQueue {

    let store: ReaderArticleStore
    private let extractor = ReaderArticleExtractor()
    private var queue: [ReadingLink] = []
    private var busy = false
    var onSaved: ((String) -> Void)?
    /// FR5-S-04: "Keep article text when a link is saved". Off, a link is
    /// saved alone and no page is loaded for it; Try again in the reader is
    /// the person asking, so it still fetches.
    var keepsArticleText: () -> Bool = { AppSettings.shared.readerKeepsArticleText }
    /// Replaced in a self-test, which hands it HTML.
    var fetch: (URL, @escaping (String?) -> Void) -> Void

    init(store: ReaderArticleStore = ReaderArticleStore()) {
        self.store = store
        let extractor = self.extractor
        // `pump` calls it on the main thread, where the extractor's web view
        // lives (FR5-P-05).
        fetch = { url, done in
            nonisolated(unsafe) let done = done
            MainActor.assumeIsolated { extractor.extract(url: url, completion: done) }
        }
    }

    func enqueue(_ link: ReadingLink, force: Bool = false) {
        guard force || keepsArticleText() else { return }
        guard force || store.article(id: link.id) == nil, !queue.contains(where: { $0.id == link.id }) else { return }
        queue.append(link)
        pump()
    }

    var isWorking: Bool { busy || !queue.isEmpty }

    private func pump() {
        guard !busy, !queue.isEmpty, let url = URL(string: queue[0].url) else {
            if !queue.isEmpty, !busy { queue.removeFirst(); pump() }
            return
        }
        busy = true
        let link = queue.removeFirst()
        fetch(url) { [weak self] json in
            guard let self else { return }
            let title = link.displayTitle
            let blocks = json.map { ReaderExtraction.blocks(fromJSON: $0, title: title) } ?? []
            let keep = ReaderExtraction.hasArticle(blocks)
            var article = ReaderArticle(linkID: link.id, url: link.url, title: title,
                                        site: link.host, byline: json.flatMap(ReaderExtraction.byline(fromJSON:)),
                                        savedAt: Date(), state: keep ? .saved : .noText, blocks: keep ? blocks : [],
                                        highlights: [])
            if let existing = self.store.article(id: link.id) { article.highlights = existing.highlights }
            self.store.save(article)
            self.busy = false
            self.onSaved?(link.id)
            self.pump()
        }
    }
}

// MARK: - FA-UX-06: a deleted link's article, in the Trash

extension ReaderArticleStore {
    static func encodeForTrash(_ article: ReaderArticle) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(article)
    }

    static func decodeTrashed(_ data: Data) -> ReaderArticle? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ReaderArticle.self, from: data)
    }
}
