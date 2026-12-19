// Grand Line - native macOS app.
//
// Vegapunk, Phase 5 ("previews"): a decision card's playable preview, the
// page a crewmate wrote for the captain to try before answering.
//
// ## Where a preview comes from
//
// Only from a pointer the reading carries: `paths.preview` in a task's entry
// of `fm-fleet-snapshot.sh --json`, in the `{path, present}` shape
// `paths.report` already has. Grand Line looks for no file of its own accord.
// The firstmate change that would write that pointer (the study's V8) is not
// made, so today no reading names one and every decision card says "No
// preview declared". The pointer is read when present, as `risk` is, so a
// later snapshot can add it with no change here.
//
// ## What a pointer comes to (`VegapunkPreviewState`)
//
//   - No pointer, a null one, or `present: false`: none, "No preview
//     declared".
//   - `present` neither true nor false (a remote home writes null, and a
//     value of any other shape is read the same way): unknown. It reads
//     differently from none and is never loaded (GL-14).
//   - `present: true`: the path is resolved, links and all, and must land on
//     a regular `.html` file inside the task's own data folder
//     (`<home>/data/<task-id>/`, where the brief is read from), at most
//     `byteCap` long. A path that is a web address, a `file://` link or
//     relative is refused, and so is one that leaves the folder through a
//     link. A file over the cap is offered in Finder instead of shown.
//     The file must be UTF-8, the charset it is served with, and must not
//     declare a shadow root in its markup: a closed one is a part of the
//     page the document-start script cannot see into (see below).
//
// The file is read where the brief is read: on the source's decode queue,
// off the main thread, for one reading's decision cards and at most
// `maximumPreviews` of them (`VegapunkSnapshotSource.addingBriefs`).
//
// ## The walls around the page
//
// `VegapunkPreviewWebView.swift` is the one place a preview is shown, and its
// header lists what holds the page in. This file owns the parts of those
// walls that are words: the content policy the page is served with, the
// content rules, the document-start script and the one URL the page has, so
// a suite can assert them without a web view.
//
// Scripts run, inline only, because the study says a preview is playable
// ("Scripts allowed, no network, no access to the app"). The study also gave
// the page one message to Swift, reporting a staged value as a pick. That
// bridge is not built: a value the page staged would travel with the answer
// the card sends, and nothing in the page may reach that path.

import Foundation

/// What a reading says about a task's preview: its `paths.preview`.
struct VegapunkPreviewPointer: Equatable, Sendable {
    var path: String?
    /// True: the file is there. False: it is not. Nil: the reading could
    /// not say.
    var present: Bool?
}

/// A preview read from disk and ready to show.
struct VegapunkPreviewDocument: Equatable, Sendable {
    let data: Data
    /// Where it was read from, with every link resolved.
    let url: URL
}

/// What one decision card's preview came to.
enum VegapunkPreviewState: Equatable, Sendable {
    /// The reading names no preview, or says the file is not there.
    case none
    /// The reading could not say whether there is one. Never loaded.
    case unknown
    /// Declared, and not shown, with the reason.
    case refused(String)
    /// Declared and there, and over the cap: offered in Finder instead.
    case tooLarge(bytes: Int, url: URL)
    /// Declared, and could not be read, with the reason.
    case unreadable(String)
    /// Read, and ready to show.
    case ready(VegapunkPreviewDocument)
}

enum VegapunkPreview {

    /// The most a preview may weigh. Room for a page with its own script,
    /// style and a few inline images, since nothing outside it loads.
    static let byteCap = 512 * 1024
    /// The most previews one reading reads.
    static let maximumPreviews = 16

    // MARK: Reading a pointer

    /// Off the main thread: each decision card's preview, by task id, read
    /// from `home` (the home the script just read).
    static func states(home: URL, snapshot: VegapunkFleetSnapshot) -> [String: VegapunkPreviewState] {
        var out: [String: VegapunkPreviewState] = [:]
        var read = 0
        for id in VegapunkDeskModel.previewTaskIDs(in: snapshot) where out[id] == nil {
            let pointer = snapshot.task(id: id)?.preview
            // Only a file that is there counts toward the cap.
            if pointer?.present == true {
                guard read < maximumPreviews else {
                    out[id] = .unreadable(Reason.tooMany)
                    continue
                }
                read += 1
            }
            out[id] = state(for: pointer, taskID: id, home: home)
        }
        return out
    }

    /// One pointer's state. A pointer that does not say the file is there is
    /// never read.
    static func state(for pointer: VegapunkPreviewPointer?, taskID: String, home: URL) -> VegapunkPreviewState {
        guard let pointer else { return .none }
        guard let present = pointer.present else { return .unknown }
        guard present else { return .none }
        return located(pointer.path, taskID: taskID, home: home)
    }

    /// What a pointer says before anything is read: for a reading that did
    /// not come through the source. It never reads a declared file as none,
    /// and never as there.
    static func unread(_ pointer: VegapunkPreviewPointer?) -> VegapunkPreviewState {
        guard let pointer else { return .none }
        guard let present = pointer.present else { return .unknown }
        return present ? .unreadable(Reason.notRead) : .none
    }

    /// The task's own data folder, where its brief is read from too.
    static func folder(home: URL, taskID: String) -> URL {
        home.appendingPathComponent("data", isDirectory: true).appendingPathComponent(taskID, isDirectory: true)
    }

    private static func located(_ declared: String?, taskID: String, home: URL) -> VegapunkPreviewState {
        guard let path = declared?.trimmedNonEmpty else { return .refused(Reason.noPath) }
        // An absolute path and nothing else: not a web address, not a
        // `file://` link, not a path relative to somewhere unsaid.
        guard path.hasPrefix("/"), !path.contains("\u{0}") else { return .refused(Reason.notAPath) }
        guard VegapunkActions.isTaskID(taskID) else { return .refused(Reason.badTask) }
        guard let folder = resolved(folder(home: home, taskID: taskID).path) else {
            return .unreadable(Reason.noFolder)
        }
        guard let real = resolved(path) else {
            let code = errno
            return .unreadable(code == ENOENT || code == ENOTDIR ? Reason.missing : errorWords(code))
        }
        guard isInside(real, folder: folder) else { return .refused(Reason.outside) }
        let ext = URL(fileURLWithPath: real).pathExtension.lowercased()
        guard ext == "html" || ext == "htm" else { return .refused(Reason.notHTML) }
        // The real path has no link left in it, so this is the file itself.
        // A FIFO or a device is refused here, before an open could block.
        var info = stat()
        guard lstat(real, &info) == 0 else { return .unreadable(errorWords(errno)) }
        guard isRegular(info) else { return .refused(Reason.notAFile) }
        let url = URL(fileURLWithPath: real)
        guard info.st_size <= byteCap else { return .tooLarge(bytes: Int(info.st_size), url: url) }
        return read(real, url: url)
    }

    /// Opens without following a link, so the file cannot be swapped for one
    /// between the checks above and the read, and checks it again.
    private static func read(_ real: String, url: URL) -> VegapunkPreviewState {
        let descriptor = open(real, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return .unreadable(errorWords(errno)) }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { return .unreadable(errorWords(errno)) }
        guard isRegular(info) else { return .refused(Reason.notAFile) }
        guard info.st_size <= byteCap else { return .tooLarge(bytes: Int(info.st_size), url: url) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        let data: Data
        do {
            data = try handle.read(upToCount: byteCap + 1) ?? Data()
        } catch {
            return .unreadable(error.localizedDescription)
        }
        guard data.count <= byteCap else { return .tooLarge(bytes: data.count, url: url) }
        guard !data.isEmpty else { return .refused(Reason.empty) }
        return checked(data, url: url)
    }

    /// The two refusals that read the page's words. The page is served as
    /// UTF-8, and a byte order mark for another encoding would outrank that
    /// header, so anything that is not UTF-8 is refused rather than read
    /// two ways. And a page may not declare a shadow root: a closed one
    /// hides its links from the document-start script, and the attribute's
    /// value can be spelled with character references, so the attribute
    /// itself is refused, in any case.
    static func checked(_ data: Data, url: URL) -> VegapunkPreviewState {
        guard let text = String(data: data, encoding: .utf8) else { return .refused(Reason.notUTF8) }
        guard text.range(of: "shadowrootmode", options: .caseInsensitive) == nil else {
            return .refused(Reason.shadowRoot)
        }
        return .ready(VegapunkPreviewDocument(data: data, url: url))
    }

    /// `realpath(3)`: every link and `..` resolved, or nil when the path is
    /// not there. (`resolvingSymlinksInPath` leaves `/var` as it is.)
    static func resolved(_ path: String) -> String? {
        guard let pointer = realpath(path, nil) else { return nil }
        defer { free(pointer) }
        return String(cString: pointer)
    }

    /// `path` is strictly inside `folder`, compared a component at a time,
    /// so a sibling folder whose name starts the same is not inside.
    static func isInside(_ path: String, folder: String) -> Bool {
        let inner = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        let outer = URL(fileURLWithPath: folder).standardizedFileURL.pathComponents
        guard inner.count > outer.count else { return false }
        return Array(inner.prefix(outer.count)) == outer
    }

    private static func isRegular(_ info: stat) -> Bool {
        (info.st_mode & S_IFMT) == S_IFREG
    }

    private static func errorWords(_ code: Int32) -> String {
        String(cString: strerror(code))
    }

    /// Each reason follows "Not shown: " or "Could not be read: ".
    enum Reason {
        static let noPath = "the reading names no file for it."
        static let notAPath = "its path is not a file on this Mac."
        static let badTask = "its task id is not one Grand Line reads."
        static let noFolder = "this task has no data folder."
        static let missing = "the file the reading names is not there now."
        static let outside = "it is outside this task\u{2019}s own folder."
        static let notHTML = "it is not an HTML file."
        static let notAFile = "it is not a regular file."
        static let empty = "the file is empty."
        static let notUTF8 = "it is not UTF-8 text."
        static let shadowRoot = "it declares a shadow root in its markup, which a preview may not do."
        static let notRead = "it was not read with this reading."
        static let tooMany = "this reading already read \(maximumPreviews) previews."
    }

    // MARK: Words

    static let noneWords = "No preview declared"
    static let unknownWords = "Not known whether a preview is declared"
    static let captionWords = "The crewmate\u{2019}s own page. It runs here with no network and no way to send, "
        + "so trying it changes nothing. Only a button below sends."

    /// The line a section shows for a state with no page, or nil for a
    /// preview that is ready.
    static func words(for state: VegapunkPreviewState) -> String? {
        switch state {
        case .none: return noneWords
        case .unknown: return unknownWords
        case .refused(let why): return "Not shown: \(why)"
        case .tooLarge(let bytes, _):
            return "Too large to show here: \(kilobytes(bytes)), and a card shows at most \(kilobytes(byteCap))."
        case .unreadable(let why): return "Could not be read: \(why)"
        case .ready: return nil
        }
    }

    /// Whole kilobytes, rounded up, so a file one byte over the cap never
    /// reads as the cap itself.
    static func kilobytes(_ bytes: Int) -> String {
        let whole = (max(0, bytes) + 1023) / 1024
        return "\(whole) KB"
    }

    // MARK: The page's walls, as words

    /// The scheme the page is served from. Nothing else answers to it.
    static let scheme = "grandline-preview"
    static let host = "card"
    static let documentPath = "/preview.html"

    /// The page's one URL.
    static var documentURL: URL {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = host
        parts.path = documentPath
        return parts.url ?? URL(fileURLWithPath: "/")
    }

    /// `url` is the page's own document. A fragment is the page moving
    /// within itself, so `ignoringFragment` lets one through.
    static func isDocument(_ url: URL, ignoringFragment: Bool = false) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        guard parts.scheme?.lowercased() == scheme, parts.host?.lowercased() == host,
              parts.path == documentPath else { return false }
        guard parts.user == nil, parts.password == nil, parts.port == nil, parts.query == nil else { return false }
        return ignoringFragment || parts.fragment == nil
    }

    /// The one navigation a preview may make: its own document, in its own
    /// frame. Nothing in a frame of its own, no new window, no download.
    static func allowsNavigation(to url: URL?, mainFrame: Bool, download: Bool) -> Bool {
        guard mainFrame, !download, let url else { return false }
        return isDocument(url, ignoringFragment: true)
    }

    /// The content policy the page is served with. Inline script and style
    /// run, an image, font or sound may be inline `data:`, and nothing else
    /// loads: no request, no frame, no form, no base. `sandbox allow-scripts`
    /// gives the page an origin of its own, so it has no storage and no frame
    /// it makes can reach another.
    static let contentPolicy: String = [
        "default-src 'none'",
        "script-src 'unsafe-inline'",
        "style-src 'unsafe-inline'",
        "img-src data:",
        "font-src data:",
        "media-src data:",
        "base-uri 'none'",
        "form-action 'none'",
        "sandbox allow-scripts",
    ].joined(separator: "; ")

    /// The headers the page arrives with. The policy has to be a header:
    /// `sandbox` is ignored in a `<meta>`.
    static var responseHeaders: [String: String] {
        [
            "Content-Type": "text/html; charset=utf-8",
            "Content-Security-Policy": contentPolicy,
            "X-Content-Type-Options": "nosniff",
            "X-DNS-Prefetch-Control": "off",
            "Referrer-Policy": "no-referrer",
            "Cache-Control": "no-store",
        ]
    }

    /// Block every request, then let the page's own scheme and inline `data:`
    /// back through. The content policy covers what a page asks to load, and
    /// these cover what WebKit would open on its own: measured, a
    /// `<link rel="preconnect">` opened a connection the policy let pass.
    static let contentRules: String = {
        let allowed = ["^\(scheme):", "^data:"]
        var rules: [[String: Any]] = [["trigger": ["url-filter": ".*"], "action": ["type": "block"]]]
        for pattern in allowed {
            rules.append(["trigger": ["url-filter": pattern], "action": ["type": "ignore-previous-rules"]])
        }
        let data = (try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "[]"
    }()

    static let ruleListIdentifier = "grandline.vegapunk.preview.local-only"

    /// Runs before the page's own script, in every frame, and closes what the
    /// content policy does not.
    ///
    /// - **Links are never followed.** Measured: a click on a link opens a
    ///   connection to the link's server before WebKit asks any policy, so
    ///   neither the content policy, the content rules nor the navigation
    ///   delegate stops it. A capture listener on the window, the first to
    ///   hear any click, cancels a click that would follow a link. A script
    ///   cannot get round it: a link's `click()` and any event dispatched at
    ///   a link do nothing, in the page or out of it, and every shadow root
    ///   is open, so the listener sees into it. The page's own click
    ///   handlers still run, and a link to a fragment of the page itself is
    ///   left alone.
    /// - **No way to a shadow root the listener cannot see**: the HTML
    ///   parse calls that make one from script are gone, and so is writing
    ///   into the page's own parse, or opening it again (which the HTML
    ///   standard says also takes the window's listeners). A file that
    ///   declares one is refused before it is served (`checked`).
    /// - **WebRTC**, which reaches the network without a request, and the
    ///   calls that raise a system sheet (sharing, sign-in, payment,
    ///   location, the camera) are taken away.
    /// - **The clipboard**: no script reads or writes it, and no page hears
    ///   a copy, a cut or a paste, so it cannot put its own words on the
    ///   captain's pasteboard.
    ///
    /// Everything it relies on is captured before the page runs, so nothing
    /// the page changes on a prototype reaches it, and what it replaces is
    /// locked. A page cannot get the originals back: the sandbox keeps every
    /// frame it makes out of its reach.
    static let documentStartScript: String = """
        (function () {
          'use strict';
          var apply = Reflect.apply;
          var defineProperty = Object.defineProperty;
          var describe = Object.getOwnPropertyDescriptor;
          var toText = String;
          function getterOf(proto, name) {
            try { var found = describe(proto, name); return found && found.get; } catch (e) { return undefined; }
          }
          function valueOf(proto, name) {
            try { return proto[name]; } catch (e) { return undefined; }
          }
          function call(fn, self, args) {
            try { return apply(fn, self, args); } catch (e) { return undefined; }
          }
          function lock(target, name, value) {
            try { defineProperty(target, name, { value: value, writable: false, configurable: false }); } catch (e) {}
          }
          var lower = String.prototype.toLowerCase;
          var charCodeAt = String.prototype.charCodeAt;
          var parentOf = getterOf(Node.prototype, 'parentNode');
          var hostOf = getterOf(ShadowRoot.prototype, 'host');
          var slotOf = getterOf(Element.prototype, 'assignedSlot');
          var textSlotOf = getterOf(Text.prototype, 'assignedSlot');
          var typeOf = getterOf(Event.prototype, 'type');
          var getAttribute = valueOf(Element.prototype, 'getAttribute');
          var pathOf = valueOf(Event.prototype, 'composedPath');
          var cancel = valueOf(Event.prototype, 'preventDefault');
          var silence = valueOf(Event.prototype, 'stopImmediatePropagation');
          var listen = valueOf(EventTarget.prototype, 'addEventListener');
          var attach = valueOf(Element.prototype, 'attachShadow');
          var clickOf = valueOf(HTMLElement.prototype, 'click');
          var dispatchOf = valueOf(EventTarget.prototype, 'dispatchEvent');
          var exec = valueOf(Document.prototype, 'execCommand');

          // A link: an element with an address to follow. One to a fragment
          // of this page stays in it, and an element with no address is not
          // one.
          function isLink(node) {
            var href = call(getAttribute, node, ['href']);
            if (typeof href !== 'string') { href = call(getAttribute, node, ['xlink:href']); }
            if (typeof href !== 'string') { return false; }
            for (var i = 0; i < href.length; i++) {
              var code = call(charCodeAt, href, [i]);
              if (code === 35) { return false; }
              if (code !== 32 && code !== 9 && code !== 10 && code !== 12 && code !== 13) { return true; }
            }
            return true;
          }
          // The node, or anything it sits in, through slots and shadow roots.
          function inLink(node) {
            for (var depth = 0; node && depth < 10000; depth++) {
              if (isLink(node)) { return true; }
              node = call(slotOf, node, []) || call(textSlotOf, node, []) || call(parentOf, node, [])
                || call(hostOf, node, []) || null;
            }
            return false;
          }
          function guard(event) {
            var type = call(typeOf, event, []);
            if (type !== 'click' && type !== 'auxclick' && type !== 'DOMActivate') { return; }
            var path = call(pathOf, event, []) || [];
            for (var i = 0; i < path.length; i++) {
              if (isLink(path[i])) { call(cancel, event, []); return; }
            }
          }
          function hush(event) { call(silence, event, []); }
          var heard = ['click', 'auxclick', 'DOMActivate'];
          for (var h = 0; h < heard.length; h++) { call(listen, window, [heard[h], guard, true]); }
          var hushed = ['copy', 'cut', 'paste'];
          for (var k = 0; k < hushed.length; k++) { call(listen, window, [hushed[k], hush, true]); }

          lock(HTMLElement.prototype, 'click', function click() {
            if (inLink(this)) { return; }
            return apply(clickOf, this, []);
          });
          lock(EventTarget.prototype, 'dispatchEvent', function dispatchEvent(event) {
            if (inLink(this)) { return false; }
            return apply(dispatchOf, this, [event]);
          });
          lock(Element.prototype, 'attachShadow', function attachShadow(init) {
            var given = init || {};
            return apply(attach, this, [{ mode: 'open', delegatesFocus: given.delegatesFocus === true,
                                          slotAssignment: given.slotAssignment }]);
          });
          var parses = [[Element.prototype, 'setHTMLUnsafe'], [ShadowRoot.prototype, 'setHTMLUnsafe'],
                        [Document, 'parseHTMLUnsafe']];
          for (var p = 0; p < parses.length; p++) {
            try { delete parses[p][0][parses[p][1]]; } catch (e) {}
          }
          lock(Document.prototype, 'write', function write() {});
          lock(Document.prototype, 'writeln', function writeln() {});
          lock(Document.prototype, 'open', function open() { return this; });

          var names = ['RTCPeerConnection', 'webkitRTCPeerConnection', 'RTCDataChannel', 'RTCSessionDescription',
                       'RTCIceCandidate', 'PaymentRequest', 'ApplePaySession'];
          for (var n = 0; n < names.length; n++) {
            try { delete window[names[n]]; } catch (e) {}
          }
          var gone = ['clipboard', 'share', 'canShare', 'credentials', 'geolocation', 'mediaDevices'];
          for (var g = 0; g < gone.length; g++) {
            try {
              defineProperty(Navigator.prototype, gone[g], { get: function () { return undefined; }, configurable: false });
            } catch (e) {}
          }
          lock(Document.prototype, 'execCommand', function execCommand(command) {
            var name = call(lower, toText(command), []);
            if (name === 'copy' || name === 'cut' || name === 'paste') { return false; }
            return apply(exec, this, arguments);
          });
        })();
        """
}
