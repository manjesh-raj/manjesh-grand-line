// Grand Line - native macOS app.
//
// The `.whiteboard` destination: a real, embedded Excalidraw canvas, three
// ways to put a diagram on it (From text, From image and Generate), and the
// list of boards kept on this Mac.
//
// ## Why the canvas is embedded rather than built
//
// Excalidraw (MIT) already is an infinite hand-drawn canvas with the whole
// toolset - shapes, arrows with real bindings, text, freehand, multi-select,
// grouping, undo, export, a library. Reimplementing that in AppKit would be a
// large, permanently-behind effort for something a mature library does well, so
// this destination hosts the real thing in a `WKWebView` and adds only what
// this app can uniquely contribute: the theme, the chrome, and the Claude call.
// The bundle is vendored and loaded from disk - see
// `native/Vendor/Excalidraw/README.md` for provenance and
// `WhiteboardAssets.swift` for how it is found. There is no CDN and no network
// path; the page's own CSP makes that structural rather than a promise.
//
// ## The page has no chrome of its own, on purpose
//
// Excalidraw owns the entire body, edge to edge inside one card. There is no
// `HelmPageToolbar` here: every canvas action (tools, colours, zoom, undo,
// export, the context menu) is already in Excalidraw's own toolbar a few
// points below, and a second strip repeating it is exactly the duplication
// §6.4 exists to remove. This page's *page-level* actions - the three ways to
// draw, then capture, copy, fit and clear - are hoisted into the shell's drill
// header cluster instead, like Review's Refresh and Hosts' add buttons.
//
// ## Boards are kept on this Mac, and synced
//
// Every board is saved as it changes, as a standard `.excalidraw` file in the
// app's data folder, and the list beside the canvas reopens any of them
// (`WhiteboardBoardHistory`, `WhiteboardBoardStore`). With the Settings switch
// on, `WhiteboardGitSync` mirrors them to the config repository on GitHub; a
// `.glbackup` carries them either way. Until that list existed a board lived only in the
// web view's memory and a relaunch started blank, so there was never an older
// saved board to migrate.

import AppKit

final class WhiteboardController: NSViewController, DaylightDrillActions, WorkspacePageToolGrouping {

    private var theme: HelmTheme = ThemeManager.shared.theme

    /// PERF-01: `lazy`, so the web view - its configuration, its content
    /// controller and its non-persistent data store - is allocated by
    /// `loadView`, its first real use, rather than when this controller is
    /// constructed. `activate()` already deferred loading content; this
    /// defers the object as well.
    private lazy var webView = WhiteboardWebView()
    /// Daylight §7's card around an embedded surface - the same treatment (and
    /// the same reason it carries no shadow: a clipping layer casts none) as
    /// Docs' playbook card.
    private let canvasCard = NSView()
    private static let cardInset: CGFloat = HelmMetrics.s3

    /// Shown until the canvas reports ready, and again - with different words -
    /// if the vendored bundle is missing entirely.
    private let overlay = NSView()
    private var overlayState: HelmEmptyState?

    // An empty board opens as a plain, empty canvas. R4-UX-07 of the fourth
    // full review once laid a "A blank board" empty state over it, with an
    // example-diagram action. The captain asked for it to go
    // (`fm/grandline-popover-redesign`): the page should open straight into
    // an empty project, ready to draw on.

    private let composer = WhiteboardComposerController()
    /// The deterministic sibling of `composer` - same canvas, same sink, no
    /// model. See `WhiteboardDSLPopover.swift`'s header for why it is a second
    /// popover on this page rather than a destination of its own.
    private let dsl = WhiteboardDSLController()
    /// Draws a diagram from a screenshot (`WhiteboardImagePopover.swift`).
    private let imageComposer = WhiteboardImageController()
    /// The saved boards and the list beside the canvas.
    private lazy var history = WhiteboardBoardHistory()
    private var canvasBesideBoardList: NSLayoutConstraint!
    private var canvasAtPageEdge: NSLayoutConstraint!

    /// Whether the board list is showing, remembered across launches.
    static let boardListVisibleKey = "fm.whiteboard.boardListVisible"
    static func isBoardListVisible(in defaults: UserDefaults = AppDefaults.store) -> Bool {
        (defaults.object(forKey: boardListVisibleKey) as? Bool) ?? true
    }

    // **Review bug B14.** These four labels used to read "Generate diagram",
    // "Draw from text", "Capture region" and "Copy image". Together with the
    // two icon buttons and the bar's own quick-access row, they left the drill
    // header no room: measured at a 1512pt window, the title "Whiteboard"
    // needed 88.5pt and was given 84.0, so it rendered "Whitebo..." - and the
    // subtitle and the search pill went with it ("An empty b...", "Se...").
    // Every other page in the app keeps its title, because no other page hands
    // the bar six actions with four of them labelled.
    //
    // Shortened rather than turned into icons: each verb stays readable, and
    // the tooltips - which is where the full sentence always lived - are
    // untouched. `AppShellDrillHeaderTitleSelfTest` measures the result.
    /// Shows and hides the board list. In the header rather than only in the
    /// "⋯" menu, so the way back is in plain sight once the list is hidden -
    /// the captain could not find the menu item. Accent-tinted while the list
    /// is showing, the Code page's snippet-list toggle's treatment.
    private lazy var boardListButton = HelmPageToolbar.iconButton(
        symbol: "sidebar.left", tooltip: Self.boardListTooltip(visible: true),
        target: self, action: #selector(boardListTapped))
    /// A new, empty board, opened on the canvas. The board list's own New
    /// board, reachable whether or not the list is showing. The board on the
    /// canvas is saved first and stays in the list.
    private lazy var newBoardButton = HelmPageToolbar.labeledButton(
        symbol: "plus.square", title: "New board",
        tooltip: "Start a new empty board (\u{2318}N) - the one on the canvas is saved and stays in the board list",
        target: self, action: #selector(newBoardTapped))
    private lazy var generateButton = HelmPageToolbar.labeledButton(
        symbol: "sparkles", title: "Generate",
        tooltip: "Describe a diagram to draw here. " + AITransparency.willSendToClaude("your description"),
        target: self, action: #selector(generateTapped))
    private lazy var dslButton = HelmPageToolbar.labeledButton(
        symbol: "point.topleft.down.to.point.bottomright.curvepath", title: "From text",
        tooltip: "Type a flowchart or sequence diagram and draw it instantly - no model, no waiting",
        target: self, action: #selector(dslTapped))
    /// Takes a drop too: a screenshot dragged onto the button opens the
    /// popover with it loaded. A screenshot dropped on the canvas itself
    /// stays a picture, which is Excalidraw's own behaviour.
    private lazy var imageButton: HelmButton = {
        let button = HelmPageToolbar.labeledButton(
            symbol: "photo", title: "From image",
            tooltip: "Draw a diagram from a screenshot - choose, paste or drop one here. "
                + AITransparency.willSendToClaude("the image"),
            target: self, action: #selector(imageTapped))
        button.dropHandler = HelmButtonDropHandler(
            canAccept: { WhiteboardImageDiagram.canRead($0) },
            onDrop: { [weak self, weak button] pasteboard in
                guard let self, let button else { return false }
                self.composer.close()
                self.dsl.close()
                return self.imageComposer.ingest(pasteboard: pasteboard, relativeTo: button)
            })
        return button
    }()
    /// The live element count, refreshed whenever something changes it. Read by
    /// the drill subtitle; never polled.
    private var elementCount = 0
    private var lastError: String?

    // MARK: Drill header (Daylight §6.4)

    var onDrillSubtitleChanged: (() -> Void)?

    /// `dslButton` leads, ahead of its AI sibling: it is the faster path and
    /// the one that works offline, so it is the one to reach for first when
    /// the captain already knows what connects to what.
    /// F15's Capture and Copy, and the canvas's Fit and Clear, are in the
    /// "⋯" menu (UI-47); each runs the handler its button did.
    /// UI-47: the bar carries the two ways to put something on the board,
    /// and the rest is behind "⋯" - six actions in the bar squeezed its
    /// search field to "Search anyt...".
    ///
    /// From image sits between them: it is the AI path for a diagram that
    /// already exists as a picture, so it reads after the typed one and before
    /// the one that invents a diagram from a description.
    ///
    /// The board-list toggle and New board lead, as their own group: both are
    /// about which board is showing rather than what goes on it.
    var drillHeaderActions: [NSView] {
        [boardListButton, newBoardButton, dslButton, imageButton, generateButton, moreMenu.button]
    }

    /// The page bar's capsules: the boards, then the three ways to draw, then
    /// More. Built once, because a segment group adopts its buttons.
    private(set) lazy var pageToolLayout: [WorkspacePageTool] = [
        .group(HelmSegmentGroup(name: "Boards", buttons: [boardListButton, newBoardButton],
                                menuSymbol: "rectangle.stack")),
        .group(HelmSegmentGroup(name: "Draw", buttons: [dslButton, imageButton, generateButton],
                                menuSymbol: "scribble.variable")),
        .view(moreMenu.button),
    ]

    #if FM_SELFTESTS
    var debugMoreMenuTitles: [String] { moreMenu.debugTitles }
    #endif

    private lazy var moreMenu = HelmOverflowMenu(items: [
        // Enablement is read as the menu opens: no bundle means no canvas to
        // act on, and a capture already in flight cannot start a second.
        .init("Capture a region (\u{2318}\u{21E7}S)\u{2026}", symbol: "camera.viewfinder",
              isEnabled: { [weak self] in WhiteboardAssets.isAvailable && !(self?.captureInFlight ?? true) },
              run: { [weak self] in self?.captureTapped() }),
        .init("Copy board as image", symbol: "doc.on.doc",
              isEnabled: { WhiteboardAssets.isAvailable },
              run: { [weak self] in self?.copyImageTapped() }),
        .init("Fit to window", symbol: "arrow.up.left.and.arrow.down.right",
              isEnabled: { WhiteboardAssets.isAvailable },
              run: { [weak self] in self?.fitTapped() }),
        .init("Clear board\u{2026}", symbol: "trash",
              isEnabled: { WhiteboardAssets.isAvailable },
              run: { [weak self] in self?.clearTapped() }),
    ], tooltip: "More - capture, copy, fit or clear")

    var drillHeaderSubtitle: String? {
        if let lastError { return lastError }
        if !WhiteboardAssets.isAvailable { return "The Excalidraw bundle is missing" }
        // S18: the page's own line while the canvas loads, never a loading
        // phrase and never "an empty board" before it can know.
        // FA-UX-03: where the boards are saved is the header's sync chip.
        let resting = "Boards save as you draw"
        guard webView.isReady else { return resting }
        if elementCount == 0 { return resting }
        let noun = elementCount == 1 ? "1 element" : "\(elementCount) elements"
        // F15: once something has been captured onto this board, the thing
        // worth saying is what was captured - the size the captain dragged,
        // and whether it carries Retina detail - beside the count they can
        // already see, and the promise that actually matters for a
        // screenshot, which is the one the captain's own reviewed mockup
        // prints. Where the board is saved is the header's sync chip
        // (FA-UX-03).
        if let lastCapture {
            return "\(lastCapture) \u{00B7} \(noun) \u{00B7} the original is never written to disk"
        }
        return noun
    }

    /// `WhiteboardCaptureScene.summary` for the most recent capture on this
    /// board, or `nil` when nothing has been captured this session. Cleared by
    /// Clear, because the subtitle would otherwise go on describing an image
    /// that is no longer on the board.
    private var lastCapture: String?
    /// Guards a second `screencapture` from being launched while the first is
    /// still waiting for a drag. Two system region pickers at once is a state
    /// macOS handles badly and the captain cannot reason about.
    private var captureInFlight = false

    // MARK: Lifecycle

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
        root.wantsLayer = true
        view = root

        canvasCard.translatesAutoresizingMaskIntoConstraints = false
        canvasCard.wantsLayer = true
        canvasCard.layer?.masksToBounds = true
        root.addSubview(history.sidebar)
        // FA-UX-03: the header chip follows the boards' sync.
        history.sidebar.onSyncStatusChange = { [weak self] in self?.onDrillSubtitleChanged?() }
        root.addSubview(canvasCard)
        canvasCard.addSubview(webView)

        overlay.translatesAutoresizingMaskIntoConstraints = false
        canvasCard.addSubview(overlay)

        // The board list runs the page's full height at its leading edge, the
        // Code page's Snippets band. Hidden, the canvas takes the page edge.
        let boardList = history.sidebar
        canvasBesideBoardList = canvasCard.leadingAnchor.constraint(equalTo: boardList.trailingAnchor,
                                                                    constant: Self.cardInset)
        canvasAtPageEdge = canvasCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.cardInset)
        NSLayoutConstraint.activate([
            boardList.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            boardList.topAnchor.constraint(equalTo: root.topAnchor),
            boardList.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            canvasCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.cardInset),
            // S03: the page frame's first-content line.
            HelmPageScaffold.pinFirstContent(canvasCard, in: root),
            canvasCard.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.cardInset),

            webView.leadingAnchor.constraint(equalTo: canvasCard.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: canvasCard.trailingAnchor),
            webView.topAnchor.constraint(equalTo: canvasCard.topAnchor),
            webView.bottomAnchor.constraint(equalTo: canvasCard.bottomAnchor),

            overlay.leadingAnchor.constraint(equalTo: canvasCard.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: canvasCard.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: canvasCard.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: canvasCard.bottomAnchor),
        ])
        applyBoardListVisibility()

        webView.onReady = { [weak self] in self?.canvasBecameReady() }
        webView.onPageError = { [weak self] message in self?.report(error: message) }
        webView.onSceneChanged = { [weak self] in
            self?.history.sceneChanged()
            self?.refreshElementCount()
        }
        wireHistory()

        composer.onGenerated = { [weak self] elements, append, done in
            guard let self else { return done("the canvas isn't connected") }
            // A fresh diagram names a new board after its description; a
            // refinement (no hint) edits the board it came from.
            let hint = self.composer.insertNameHint
            self.insert(elements: elements, append: append, startsDiagram: hint != nil,
                        nameHint: hint, fromComposer: true, completion: done)
        }
        imageComposer.onGenerated = { [weak self] elements, append, name, done in
            guard let self else { return done("the canvas isn't connected") }
            self.insert(elements: elements, append: append, startsDiagram: true,
                        nameHint: name ?? "Diagram from a screenshot", completion: done)
        }
        composer.onBoardSnapshot = { [weak self] done in
            self?.snapshotBoard(completion: done)
        }
        // The *same* sink the AI path uses, deliberately: one place turns a
        // skeleton into elements on this canvas, so the two paths cannot drift
        // apart about what "insert" means or how a canvas-side refusal is
        // reported.
        dsl.onInsert = { [weak self] elements, files, append, done in
            guard let self else { return done("the canvas isn't connected") }
            self.insert(elements: elements, files: files, append: append, startsDiagram: true,
                        nameHint: nil, completion: done)
        }

        ThemeManager.shared.observe { [weak self] theme in
            self?.theme = theme
            self?.applyTheme()
        }

        // The page is only loaded here, on the destination's first mount, and
        // never restarted afterwards - so a session that never opens the
        // Whiteboard never starts a web content process at all, and a second
        // visit never discards the captain's board.
        if webView.activate() {
            showLoading(island: .canvas,
                        caption: "Loading Excalidraw from this machine \u{00B7} nothing is fetched from the network")
        } else {
            showOverlay(symbol: "exclamationmark.triangle",
                        title: "No whiteboard bundle",
                        body: WhiteboardAssets.missingBundleMessage)
            dslButton.isEnabled = false
            imageButton.isEnabled = false
            generateButton.isEnabled = false
            newBoardButton.isEnabled = false
        }
        applyTheme()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // Both halves of the gate re-derive themselves from live state, so a
        // visit only ever corrects a stale reading.
        webView.refreshDisplayGating()
        refreshElementCount()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        composer.close()
        dsl.close()
        imageComposer.close()
    }

    // MARK: Canvas

    private func canvasBecameReady() {
        hideOverlay()
        lastError = nil
        pushTheme()
        refreshElementCount()
        history.canvasBecameReady()
    }

    /// The one way a drawn diagram reaches the canvas, for all three paths.
    ///
    /// `startsDiagram` marks a new diagram (From text, From image, a first
    /// Generate) rather than a refinement. A new diagram that *replaces* the
    /// board goes onto a new board when the one showing is saved and has
    /// something on it, so replacing never costs a board its work - the old
    /// board stays in the list.
    private func insert(elements: [[String: Any]],
                        files: [[String: Any]] = [],
                        append: Bool,
                        startsDiagram: Bool,
                        nameHint: String?,
                        fromComposer: Bool = false,
                        completion: @escaping (String?) -> Void) {
        let place = { [weak self] in
            guard let self else { return completion("the canvas isn't connected") }
            if startsDiagram { self.history.nameNextSave(nameHint) }
            self.load(elements: elements, files: files, append: append, completion: completion)
        }
        if startsDiagram, !append, history.shouldStartNewBoardForReplace {
            // From text or From image ends a Generate conversation about the
            // old board; a fresh Generate is that conversation's own first turn.
            history.startNewBoard(quietly: fromComposer, completion: place)
        } else {
            place()
        }
    }

    private func load(elements: [[String: Any]],
                      files: [[String: Any]] = [],
                      append: Bool,
                      completion: @escaping (String?) -> Void) {
        var payload: [String: Any] = ["elements": elements, "mode": append ? "append" : "replace"]
        // Only sent when there is artwork to send, so a build with no icons -
        // and every pre-icon saved board reloaded through this path - hands the
        // page exactly the payload it always got.
        if !files.isEmpty { payload["files"] = files }
        webView.call("loadScene", payload: payload) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let body):
                self.elementCount = (body["count"] as? Int) ?? self.elementCount
                self.lastError = nil
                self.onDrillSubtitleChanged?()
                self.refreshElementCount()
                completion(nil)
            case .failure(let error):
                completion(error.message)
            }
        }
    }

    /// Reads the live board back as element skeletons, for a refine turn.
    ///
    /// Taken fresh on every turn rather than cached from the last generation:
    /// the captain can move, delete and draw with Excalidraw's own tools
    /// between two AI turns, and a refinement built from a stale copy would
    /// silently undo whatever they did in between.
    private func snapshotBoard(completion: @escaping (Result<[[String: Any]], WhiteboardBridgeError>) -> Void) {
        guard webView.isReady else {
            completion(.failure(WhiteboardBridgeError(message: "the canvas is still starting up")))
            return
        }
        webView.call("snapshot") { result in
            switch result {
            case .success(let body):
                let elements = (body["elements"] as? [[String: Any]]) ?? []
                completion(.success(elements))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    private func refreshElementCount() {
        guard webView.isReady else { return }
        webView.call("stats") { [weak self] result in
            guard let self, case .success(let body) = result else { return }
            let count = (body["count"] as? Int) ?? 0
            guard count != self.elementCount else { return }
            self.elementCount = count
            self.onDrillSubtitleChanged?()
        }
    }

    private func report(error: String) {
        lastError = error
        AppLog.lifecycle.error("whiteboard page error: \(error, privacy: .public)")
        onDrillSubtitleChanged?()
    }

    // MARK: Actions

    @objc private func generateTapped() {
        // One popover at a time: they write to the same board and both want
        // the keyboard, so a second one opening over the first is confusing
        // rather than useful.
        dsl.close()
        composer.toggle(relativeTo: generateButton)
    }

    @objc private func dslTapped() {
        composer.close()
        imageComposer.close()
        dsl.toggle(relativeTo: dslButton)
    }

    @objc private func imageTapped() {
        composer.close()
        dsl.close()
        imageComposer.toggle(relativeTo: imageButton)
    }

    // MARK: Board list

    private func wireHistory() {
        history.hostView = view
        history.readScene = { [weak self] done in
            guard let self, self.webView.isReady else {
                return done(.failure(WhiteboardBridgeError(message: "the canvas is still starting up")))
            }
            self.webView.call("getScene") { result in
                switch result {
                case .failure(let error):
                    done(.failure(error))
                case .success(let body):
                    guard let json = body["json"] as? String else {
                        return done(.failure(WhiteboardBridgeError(message: "the canvas returned no scene")))
                    }
                    done(.success(.init(json: json, count: (body["count"] as? Int) ?? 0,
                                        firstText: (body["firstText"] as? String) ?? "")))
                }
            }
        }
        history.writeScene = { [weak self] json, done in
            guard let self, self.webView.isReady else { return done("the canvas is still starting up") }
            var payload: [String: Any] = [:]
            if let json { payload["json"] = json }
            self.webView.call("setScene", payload: payload) { [weak self] result in
                switch result {
                case .failure(let error):
                    done(error.message)
                case .success(let body):
                    self?.elementCount = (body["count"] as? Int) ?? 0
                    self?.lastCapture = nil
                    self?.onDrillSubtitleChanged?()
                    done(nil)
                }
            }
        }
        // A board's picture for the list: the canvas through `exportImage`,
        // or a saved scene through `renderScene`, which leaves the canvas
        // alone. The `dark` flag picks the theme, whatever the canvas shows.
        history.renderThumbnail = { [weak self] json, dark, done in
            guard let self, self.webView.isReady else {
                return done(.failure(WhiteboardBridgeError(message: "the canvas is still starting up")))
            }
            var payload: [String: Any] = ["maxWidthOrHeight": WhiteboardBoardHistory.thumbnailPixels,
                                          "padding": 12, "dark": dark]
            if let json { payload["json"] = json }
            self.webView.call(json == nil ? "exportImage" : "renderScene", payload: payload) { result in
                switch result {
                case .failure(let error):
                    done(.failure(error))
                case .success(let body):
                    guard let url = body["dataURL"] as? String,
                          let png = WhiteboardCaptureScene.png(fromDataURL: url) else {
                        return done(.failure(WhiteboardBridgeError(message: "the picture was not a PNG")))
                    }
                    done(.success(png))
                }
            }
        }
        // A conversation is about one board: switching boards ends it.
        history.onBoardSwitched = { [weak self] in
            self?.composer.endSession(note: "Switched boards. The next diagram starts a new conversation.")
        }
    }

    @objc private func boardListTapped() {
        toggleBoardList()
    }

    @objc private func newBoardTapped() {
        startNewBoard()
    }

    /// ⌘N on this page (`ContextualNewAction.whiteboardBoard`).
    func newBoardFromMenu() {
        startNewBoard()
    }

    private func startNewBoard() {
        guard WhiteboardAssets.isAvailable else { return }
        history.startNewBoard()
    }

    /// The header button, and Go > Toggle Page Column (⌥⌘⇧S) while this page
    /// is showing.
    func toggleBoardList() {
        AppDefaults.store.set(!Self.isBoardListVisible(), forKey: Self.boardListVisibleKey)
        applyBoardListVisibility()
    }

    static func boardListTooltip(visible: Bool) -> String {
        visible ? "Hide the board list (\u{2325}\u{2318}\u{21E7}S)" : "Show the board list (\u{2325}\u{2318}\u{21E7}S)"
    }

    private func applyBoardListVisibility() {
        let visible = Self.isBoardListVisible()
        boardListButton.tint = visible ? .accent : nil
        boardListButton.toolTip = Self.boardListTooltip(visible: visible)
        history.sidebar.isHidden = !visible
        // Gotcha (15): a hidden view still sits in the constraint graph, so
        // the canvas's edge swaps rather than leaning on the hidden list.
        canvasBesideBoardList.isActive = visible
        canvasAtPageEdge.isActive = !visible
    }

    /// The Straw Hat crew's "draw it out" handoff (phase 3, M3.1 / M3.2) -
    /// Usopp pointing an idea at this page's own diagram generator.
    ///
    /// **The same entry point the toolbar button uses**, not a second one:
    /// one `composer.toggle(relativeTo:)` call, the same popover, the same
    /// Generate button, the same `WhiteboardDiagram.run`. All this adds is
    /// arriving with the description already typed in - which is the app's
    /// own convention for a deep link (every `open*(id:)` wrapper in
    /// `AppShellController` reveals the record rather than only selecting its
    /// page), and is what stops a handoff from discarding the very idea it
    /// was about.
    ///
    /// Nothing is generated: the prefill is text in a field the captain reads
    /// and edits, and Generate is still their own press.
    /// Returns whether the composer actually opened. A caller that only
    /// wanted the page (or arrived while this destination is not showing) is
    /// told rather than left assuming.
    @discardableResult
    func openDiagramComposer(prefill: String?) -> Bool {
        // **`NSPopover.show(relativeTo:of:preferredEdge:)` raises
        // `NSInvalidArgumentException` - "view has no window" - rather than
        // no-opping**, and `generateButton` lives in the shell's *drill
        // header*, which carries the actions of whichever destination is
        // currently showing. So it genuinely has no window whenever this page
        // is not the one on screen.
        //
        // Found by an injected regression rather than by reading the code: a
        // deliberately broken version of `AppShellController.
        // openDestinationForCrew` reached here for a non-Whiteboard handoff
        // and took the whole process down with an uncaught exception. In
        // production that path is guarded (`dest == .whiteboard` plus a
        // `show(.whiteboard)` immediately before), but "should be in a window
        // by now" is not a safe assumption to hand an API that throws - this
        // app has crashed on that exact class once before (a cross-view
        // constraint activated one line too early, `fm/grandline-docs-no-window-fix`).
        //
        // The prefill still lands either way, so a captain who navigates here
        // themselves finds the idea already typed in.
        if let prefill, !prefill.isEmpty {
            composer.setPrompt(prefill)
        }
        guard generateButton.window != nil else {
            AppLog.ui.info("whiteboard: diagram composer asked for while the page is not showing - left closed")
            return false
        }
        // Idempotent for the handoff's sake: `toggle` would *close* a composer
        // that a captain already had open, which is the opposite of what a
        // "draw it out" link says it does.
        if !composer.isShown {
            composer.toggle(relativeTo: generateButton)
        }
        return true
    }

    // MARK: F15 - capture and copy

    /// The seam every self-test replaces: how a region actually gets captured.
    /// Production leaves it `nil` and the real `ScreenRegionCapture` runs; a
    /// suite installs a closure and drives the whole pipeline with bytes it
    /// made itself, so nothing about the flow needs a screen to be exercised.
    var captureProvider: ((@escaping (ScreenRegionCapture.Result) -> Void) -> Void)?

    /// Where a copied image is written. Injectable for the same reason - a
    /// suite must never clobber the captain's real clipboard.
    var copyPasteboard: NSPasteboard = .general

    @objc func captureTapped() {
        // GL-09. `screencapture -i` draws its crosshair over the whole display,
        // including this app's own lock overlay - see `AppLockedSurface.
        // screenCapture`.
        guard AppLockGate.shared.allows(.screenCapture) else { return }
        guard !captureInFlight else { return }
        guard webView.isReady else {
            Feedback.report("The canvas is still starting up - try that again in a moment.",
                            kind: .warning, persistence: .transient, in: view)
            return
        }
        captureInFlight = true

        let provider = captureProvider ?? { done in ScreenRegionCapture.capture(completion: done) }
        provider { [weak self] result in
            guard let self else { return }
            self.captureInFlight = false
            switch result.outcome {
            case .cancelled:
                // Deliberately silent. Escaping out of a region drag is a
                // decision, not an error, and a toast for it would fire every
                // time the captain changed their mind.
                break
            case .failed(let message):
                // `.lasting`: a capture that could not run is still true after
                // a toast fades, and the captain will want to know why the
                // board stayed empty (GL-30's own dividing line).
                Feedback.report(message, kind: .failure, persistence: .lasting,
                                in: self.view, id: "whiteboard.capture.failed")
                AppLog.ui.error("whiteboard capture failed: \(message, privacy: .public)")
            case .captured:
                guard let image = result.image else { return }
                self.place(capture: image)
            }
        }
    }

    /// Encode, find the bottom of what is already on the board, and insert.
    ///
    /// The board is read back first rather than assumed empty: a capture
    /// appends *below* whatever is there, so a captain who already drew
    /// something does not have it overwritten by a screenshot dropped at the
    /// origin. A snapshot that fails is not fatal - the capture still lands, at
    /// the origin, which is what an empty board would have done anyway.
    private func place(capture image: NSImage) {
        guard let encoded = WhiteboardCaptureScene.pngCapture(from: image) else {
            Feedback.report("That capture could not be read as an image.",
                            kind: .failure, persistence: .lasting,
                            in: view, id: "whiteboard.capture.failed")
            return
        }
        snapshotBoard { [weak self] result in
            guard let self else { return }
            let bottom: Double?
            switch result {
            case .success(let elements): bottom = WhiteboardCaptureScene.boardBottom(of: elements)
            case .failure: bottom = nil
            }
            let fileID = WhiteboardCaptureScene.fileID()
            let payload = WhiteboardCaptureScene.payload(for: encoded, fileID: fileID, boardBottom: bottom)
            self.load(elements: payload.elements, files: payload.files, append: true) { error in
                if let error {
                    Feedback.report("The capture could not be placed on the board - \(error)",
                                    kind: .failure, persistence: .lasting,
                                    in: self.view, id: "whiteboard.capture.failed")
                    return
                }
                Feedback.clear(id: "whiteboard.capture.failed")
                self.lastCapture = WhiteboardCaptureScene.summary(for: encoded)
                self.onDrillSubtitleChanged?()
                Feedback.report("Captured - annotate it, then Copy image.",
                                kind: .done, persistence: .transient, in: self.view)
            }
        }
    }

    @objc func copyImageTapped() {
        // GL-09: the board behind the lock overlay is still the captain's, and
        // this writes it to a clipboard anything can read.
        guard AppLockGate.shared.allows(.whiteboardCopy) else { return }
        guard webView.isReady else {
            Feedback.report("The canvas is still starting up - try that again in a moment.",
                            kind: .warning, persistence: .transient, in: view)
            return
        }
        // `maxWidthOrHeight` is bounded from here rather than left to the page:
        // the PNG comes back base64-encoded inside one bridge reply, so an
        // unbounded export is an unbounded string (GL-35).
        webView.call("exportImage", payload: ["maxWidthOrHeight": 4096, "padding": 16]) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let error):
                Feedback.report("The board could not be copied - \(error.message)",
                                kind: .failure, persistence: .transient, in: self.view)
            case .success(let body):
                guard let url = body["dataURL"] as? String,
                      let png = WhiteboardCaptureScene.png(fromDataURL: url) else {
                    Feedback.report("The board exported something that was not a PNG.",
                                    kind: .failure, persistence: .transient, in: self.view)
                    return
                }
                let written = WhiteboardCaptureScene.writeToPasteboard(png: png, pasteboard: self.copyPasteboard)
                guard written > 0 else {
                    Feedback.report("The image could not be written to the clipboard.",
                                    kind: .failure, persistence: .transient, in: self.view)
                    return
                }
                let width = (body["width"] as? Int) ?? 0
                let height = (body["height"] as? Int) ?? 0
                let size = (width > 0 && height > 0) ? " (\(width) \u{00D7} \(height))" : ""
                Feedback.report("Board copied as a PNG\(size).",
                                kind: .done, persistence: .transient, in: self.view)
            }
        }
    }

    @objc private func fitTapped() {
        webView.call("fitToContent")
    }

    @objc private func clearTapped() {
        // A board can hold real work, and unlike Excalidraw's own in-canvas
        // "Reset the canvas" this button is one click from a header, so it asks
        // first. `Toast.showUndo` is deliberately not used: the elements are
        // gone from the page's memory once cleared, so an "Undo" here could
        // only lie - Excalidraw's own ⌘Z is the real undo and still works.
        // G3: themed; Return still clears, as it did here.
        guard HelmConfirm.confirm(
            title: "Clear the whiteboard?",
            body: elementCount > 0
                ? "This removes all \(elementCount) elements from the board. \u{2318}Z on the canvas can undo it."
                : "The board is already empty.",
            confirmTitle: "Clear",
            destructive: true,
            symbol: "eraser.fill",
            hue: .rose) else { return }
        webView.call("clear") { [weak self] result in
            guard let self else { return }
            if case .success = result {
                self.elementCount = 0
                // The capture is gone with everything else, so the subtitle
                // must stop describing it (GL-14: a stale reading is worse
                // than none).
                self.lastCapture = nil
                self.onDrillSubtitleChanged?()
                // A cleared board has nothing left to refine, so the diagram
                // conversation ends with it - otherwise the next visit to the
                // composer would offer to revise a diagram that is gone.
                self.composer.endSession(
                    note: "Board cleared. The next diagram starts a new conversation.")
            }
        }
    }

    // MARK: Overlay

    private func showOverlay(symbol: String, title: String, body: String) {
        overlayState?.removeFromSuperview()
        let state = HelmEmptyState(symbol: symbol, title: title, body: body,
                                   size: .standard, boxed: false,
                                   hue: RailDestination.whiteboard.domainHue,
                                   artwork: RailDestination.whiteboard.drillHeaderArtwork)
        state.translatesAutoresizingMaskIntoConstraints = false
        overlay.addSubview(state)
        NSLayoutConstraint.activate([
            state.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
            state.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
            state.topAnchor.constraint(equalTo: overlay.topAnchor),
            state.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),
        ])
        overlayState = state
        overlay.isHidden = false
        state.applyTheme(theme)
        onDrillSubtitleChanged?()
    }

    /// S18: the island's own shape while its bundle loads, rather than the
    /// empty-state component, which means "nothing here".
    private var loadingState: HelmSkeletonList?
    /// The loader is fading out: the page is ready, the overlay is going.
    private var overlayLeaving = false

    private func showLoading(island: HelmSkeletonRow.Shape, caption: String) {
        overlayState?.removeFromSuperview()
        overlayState = nil
        loadingState?.removeFromSuperview()
        let state = HelmSkeletonList(island: island, caption: caption)
        overlay.addSubview(state)
        NSLayoutConstraint.activate([
            state.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: HelmMetrics.s4),
            state.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -HelmMetrics.s4),
            state.topAnchor.constraint(equalTo: overlay.topAnchor, constant: HelmMetrics.s4),
            state.bottomAnchor.constraint(equalTo: overlay.bottomAnchor, constant: -HelmMetrics.s4),
        ])
        loadingState = state
        overlay.isHidden = false
        state.applyTheme(theme)
    }

    #if FM_SELFTESTS
    var debugLoadingState: HelmSkeletonList? { overlay.isHidden ? nil : loadingState }
    #endif

    private func hideOverlay() {
        // S18: the loader cross-fades out when the bridge says ready.
        guard loadingState != nil, !overlay.isHidden else {
            overlay.isHidden = true
            onDrillSubtitleChanged?()
            return
        }
        overlayLeaving = true
        HelmMotion.fade(overlay, to: 0, duration: HelmMotion.stateDuration, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + HelmMotion.stateDuration) { [weak self] in
            guard let self else { return }
            self.overlayLeaving = false
            self.overlay.isHidden = true
            self.overlay.alphaValue = 1
            self.loadingState?.removeFromSuperview()
            self.loadingState = nil
        }
        onDrillSubtitleChanged?()
    }

    // MARK: Theme

    private func applyTheme() {
        // `ThemeManager.swift`'s checklist item 2 - Sticky Board and Code
        // Preview shipped this same gap and it produced the identical "half
        // themed" report: layer-backed fills (this page's root, card,
        // overlay) already tracked the theme, so a self-test asserting only
        // those colours would still pass, while every system-semantic colour
        // in this subtree (the composer's scroller/field editor/checkbox
        // chrome, focus rings) followed the OS's own light/dark instead of
        // the in-app one. Force it here too.
        view.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)

        view.layer?.backgroundColor = HelmTheme.nsColor(theme.backgroundHex).cgColor
        HelmCard.applyCardSurface(to: canvasCard, theme: theme,
                                  cornerRadius: HelmMetrics.rCard,
                                  daylightRadius: HelmMetrics.dSurface)
        overlay.wantsLayer = true
        // Opaque, unlike Docs' transparent empty-state container: this one sits
        // *over* a live web view rather than beside it, so it has to hide what
        // is behind it.
        overlay.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        overlayState?.applyTheme(theme)
        loadingState?.applyTheme(theme)
        history.sidebar.applyTheme(theme)
        pushTheme()
    }

    /// Excalidraw has its own light/dark concept, and it follows this app's
    /// rather than the OS's - a light Helm theme with a dark canvas (or the
    /// reverse) is the jarring outcome, and the whole point of the destination
    /// is that it reads as part of the app.
    private func pushTheme() {
        guard webView.isReady else { return }
        webView.call("setTheme", payload: [
            "theme": theme.mode == .dark ? "dark" : "light",
            "island": Self.islandTokens(for: theme),
        ])
    }

    /// M1 of the UI modernization audit (§3M): "match Excalidraw's island
    /// radius/fill via its CSS custom properties if exposed".
    ///
    /// They are exposed - `.Island` reads `--island-bg-color`,
    /// `--border-radius-lg` and `--shadow-island` off the document root - so
    /// this is the cheap seam-hider that finding asks for and needed no patch
    /// to the vendored bundle. Excalidraw's zoom pill, its library panel and
    /// its stats panel are all `.Island`s, which is the chrome the report
    /// measured as "differing" beside a themed native page.
    ///
    /// Three deliberate calls in here:
    ///
    /// - **The fill is `chromeBackgroundHex`, this app's own card token**, so
    ///   an island reads as the same surface as every `HelmCard` around it -
    ///   in all fourteen palettes, not just the Daylight family, because it
    ///   resolves through `HelmTheme` rather than a literal.
    /// - **The radius is `rCard` (12), not `dSurface` (16).** `--border-radius-lg`
    ///   is Excalidraw's own *large* radius token and has 47 usages inside
    ///   that bundle, several of them small controls; 12 is this app's card
    ///   radius and a modest, coherent step up from Excalidraw's own 8, where
    ///   16 would visibly bloat its smaller buttons. Excalidraw's
    ///   `--border-radius-md` is left alone - a third-party widget's own
    ///   small-control radius is its business.
    /// - **The shadow is `HelmCard.elevation`'s resting level, re-expressed as
    ///   CSS**, so an island floats by the same amount a card does rather than
    ///   by Excalidraw's own three-layer stack. Two numbers rather than a
    ///   faithful port: an `NSShadow`'s blur radius is roughly twice a CSS
    ///   blur, which is the one conversion this mapping has to make.
    static func islandTokens(for theme: HelmTheme) -> [String: String] {
        let shadow = HelmCard.elevation(for: theme)
        let blur = shadow.shadowBlurRadius / 2
        let dy = -shadow.shadowOffset.height
        let colour = shadow.shadowColor ?? .black
        return [
            "bg": cssHex(theme.chromeBackgroundHex),
            "radius": "\(HelmMetrics.rCard)px",
            "shadow": "0px \(fmt(dy))px \(fmt(blur))px 0px \(cssRGBA(colour))",
        ]
    }

    private static func cssHex(_ hex: String) -> String {
        hex.hasPrefix("#") ? hex : "#" + hex
    }

    private static func fmt(_ value: CGFloat) -> String {
        String(format: "%.1f", Double(value))
    }

    private static func cssRGBA(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? color
        let r = Int((c.redComponent * 255).rounded())
        let g = Int((c.greenComponent * 255).rounded())
        let b = Int((c.blueComponent * 255).rounded())
        return "rgba(\(r), \(g), \(b), \(fmt(c.alphaComponent)))"
    }

    // MARK: Probe / self-test surface

    #if FM_SELFTESTS
    var debugWebView: WhiteboardWebView { webView }
    var debugCanvasCard: NSView { canvasCard }
    var debugOverlayVisible: Bool { !overlay.isHidden && !overlayLeaving }
    /// Every view laid over the canvas that is showing right now, apart from
    /// the loading overlay. An empty board opens as a plain canvas, so this
    /// is empty once the canvas is ready.
    var debugCanvasCoverViews: [NSView] {
        canvasCard.subviews.filter { $0 !== webView && $0 !== overlay && !$0.isHidden }
    }
    var debugComposer: WhiteboardComposerController { composer }
    var debugImageComposer: WhiteboardImageController { imageComposer }
    var debugImageButton: HelmButton { imageButton }
    var debugHistory: WhiteboardBoardHistory { history }
    var debugBoardListButton: HelmButton { boardListButton }
    var debugNewBoardButton: HelmButton { newBoardButton }
    /// F15: what the drill subtitle is saying about the last capture, which is
    /// also the signal `WhiteboardCaptureViewSelfTest` waits on to know a
    /// capture finished landing.
    var debugLastCaptureSummary: String? { lastCapture }
    func debugLoad(elements: [[String: Any]], append: Bool, completion: @escaping (String?) -> Void) {
        load(elements: elements, append: append, completion: completion)
    }
    func debugLoadWithFiles(elements: [[String: Any]], files: [[String: Any]], append: Bool,
                            completion: @escaping (String?) -> Void) {
        load(elements: elements, files: files, append: append, completion: completion)
    }
    func debugSnapshotBoard(completion: @escaping (Result<[[String: Any]], WhiteboardBridgeError>) -> Void) {
        snapshotBoard(completion: completion)
    }
    /// Re-themes this instance directly, bypassing `ThemeManager.shared.
    /// setTheme` - which persists to real `UserDefaults` - so a self-test
    /// theme sweep never clobbers the captain's own saved preference on a
    /// shared dev machine (`StickyBoardController.debugApplyTheme`/
    /// `UnifiedSearch.swift`'s own `debugApplyTheme` establish this pattern).
    func debugApplyTheme(_ theme: HelmTheme) {
        self.theme = theme
        applyTheme()
    }
    #endif
}

// FA-UX-03: the boards' sync, as the header's one chip shows it.
extension WhiteboardController: WorkspaceSyncStatusProviding {
    var workspaceSyncInput: SyncChipInput {
        guard history.store.gitSync != nil else { return .notSetUp }
        return history.sidebar.syncStatus?.chipInput ?? .checking
    }
}
