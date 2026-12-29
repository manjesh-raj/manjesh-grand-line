// Grand Line - native macOS app.
//
// The `.codePreview` destination: paste code, see it highlighted properly,
// keep as many snippets open as you like, and have every one of them still be
// there - and on GitHub - next time.
//
// ## What it is
//
// A real, vendored Monaco Editor (the engine behind VS Code) in a `WKWebView`,
// fully offline - see `native/Vendor/Monaco/README.md` for provenance and
// `CodePreviewAssets.swift` for how the bundle is found. The captain chose
// Monaco specifically, over a lighter CodeMirror embed and over a native
// `NSTextView` highlighter, after reviewing all three.
//
// ## What it deliberately is not
//
// Not an IDE. No language servers, no IntelliSense, no completion, no
// project awareness, no network of any kind. The page imports Monaco's
// *editor* contributions (find, folding, bracket matching, multi-cursor, the
// context menu) and a hand-picked set of Monarch tokenizers, and none of its
// `vs/language/*` services. "Read and highlight, plus basic editing" is the
// bar, and the omissions are enforced at the bundle level rather than by
// turning features off at runtime.
//
// ## Why the chrome around the editor is AppKit
//
// The page is the editor surface and nothing more: the tab bar, the toolbar,
// the language picker and the status line are all real AppKit here, built out
// of this app's own components.
//
// That is the opposite call from `WhiteboardController`, which gives Excalidraw
// the whole body and hoists its three page actions into the drill header - and
// the difference is what each library ships. Excalidraw ships a complete
// toolbar, so re-drawing it natively would be pure duplication. `monaco-editor`
// ships **no** tab bar and **no** status bar (those are VS Code *workbench*
// features), so they have to be built either way; building them in HTML would
// put a second, un-themed visual language inside an app whose own self-tests
// ban a stock button bezel. Building them in AppKit also means `TabChipView`
// gives this page the same chips, the same right-click rename, and the same
// accessibility treatment Console's tabs already have.
//
// The drill header's action cluster is therefore empty, exactly like Console's
// and for the same stated reason: every action lives in this page's own
// toolbar a few points below, and hoisting copies is the duplication §6.4
// exists to remove. What the header does carry is the live subtitle.
//
// ## Persistence
//
// Automatic, with no Save button anywhere: an edit reaches disk when the
// page's 500ms debounce fires and reaches GitHub a few seconds after that. See
// `CodePreviewStore`'s header for the on-disk layout and why a snippet is a
// real file rather than a row in a YAML document.
//
// One behaviour worth knowing: a brand-new tab is **not** written until it has
// content. Opening the destination and looking at it must not commit an empty
// file to the captain's config repo.

import AppKit

final class CodePreviewController: NSViewController, DaylightDrillActions {

    // MARK: One open tab

    /// A snippet the captain has open.
    ///
    /// `key` and `name` are two different identities on purpose. The page keys
    /// its editor models by `key`, which is minted once and never changes, so
    /// Monaco keeps a snippet's undo history and scroll position across a
    /// rename. `name` is the filename *and* the tab label *and* (through its
    /// extension) the language - see `CodePreviewStore`'s header - so it
    /// changes whenever the captain renames a tab or picks a language, and
    /// nothing page-side has to care.
    private final class OpenSnippet {
        let key: String
        var name: String
        var content: String
        /// `false` until this snippet has had real content and been written.
        /// A tab opened and never typed into leaves nothing on disk.
        var persisted: Bool
        /// Set once the captain picks a language by hand. Detection never
        /// overrides a deliberate choice, however plain the file looks
        /// afterwards.
        var languageOverridden = false
        /// The editor holds text the disk does not have yet: set by the
        /// page's `pending` message on the first keystroke of a burst,
        /// cleared when its debounced `change` has been written.
        var hasPendingEdit = false
        let chip: TabChipView

        init(key: String, name: String, content: String, persisted: Bool, chip: TabChipView) {
            self.key = key
            self.name = name
            self.content = content
            self.persisted = persisted
            self.chip = chip
        }

        var language: CodePreviewLanguage { CodePreviewLanguage.forFilename(name) }
    }

    // MARK: State

    private let store: CodePreviewStore
    private var theme: HelmTheme = ThemeManager.shared.theme
    private var open: [OpenSnippet] = []
    private var currentKey: String?
    private var cursor = CodePreviewCursor(line: 1, column: 1, selected: 0, lines: 0)
    private var syncStatus: CodePreviewGitSync.Status = .synced
    private var lastError: String?
    /// Loaded from disk exactly once, on the destination's first mount. A
    /// later re-read would fight whatever the captain has open.
    private var hasRestored = false
    /// True only while `restoreSnippetsIfNeeded` is building the strip, so
    /// its per-snippet `addTab` calls do not each write a partial tab order.
    private var isRestoring = false
    /// How many snippets the first restore found. Zero is the one reading that
    /// can legitimately be stale - see `retryRestoreIfCloneArrivedLate`.
    private var restoredCount = 0

    // MARK: Views

    private let toolbar = HelmPageToolbar()
    private let tabsStack = NSStackView()
    /// The tab strip scrolls sideways once the tabs outgrow the toolbar, so a
    /// page with forty snippets open shows forty reachable tabs rather than
    /// forty chips crushed to nothing. The `+` sits outside it, so creating a
    /// snippet never scrolls away.
    private let tabStrip = NSView()
    private let tabScroll = CodePreviewTabStripScrollView()
    private let tabsDocument = NSView()
    private lazy var sidebarButton = HelmPageToolbar.iconButton(
        symbol: "sidebar.left", tooltip: "Hide the snippet list (\u{2318}B)",
        target: self, action: #selector(toggleSidebarTapped))

    // MARK: The snippet list (left column)

    /// See `CodePreviewFileSidebar`'s header for why it is a flat list and
    /// why it wears `HelmPageSidebar`'s recipe rather than being one.
    private let sidebar = CodePreviewFileSidebar()
    private let resizeHandle = CodePreviewSidebarResizeHandle()
    private var sidebarVisible = CodePreviewSidebarPreferences.isVisible()
    /// Below `NSLayoutPriorityWindowSizeStayPut` (gotcha (13)): the column's
    /// width reaches `bodyContainer` through this page, so a required one
    /// would be a floor on how narrow the captain's window may get.
    private var sidebarWidth: NSLayoutConstraint!
    /// The editor's leading edge, which is the one constraint showing and
    /// hiding the column swaps - the neighbour collapses, not the column
    /// (gotcha (17)'s footnote): the column has a real header row and filter
    /// field, so a required `width == 0` on it would be a conflict.
    private var editorBesideSidebar: NSLayoutConstraint!
    private var editorAtPageEdge: NSLayoutConstraint!
    private lazy var plusButton = HelmPageToolbar.iconButton(
        symbol: "plus", tooltip: "New snippet",
        target: self, action: #selector(newSnippetTapped))
    private let languagePicker = HelmPopUpButton()
    private lazy var findButton = HelmPageToolbar.iconButton(
        symbol: "magnifyingglass", tooltip: "Find in this snippet (⌘F)",
        target: self, action: #selector(showFind))
    private lazy var wrapButton = HelmPageToolbar.iconButton(
        symbol: "text.alignleft", tooltip: "Toggle soft wrap",
        target: self, action: #selector(toggleWrapTapped))
    // Font size is the app's own shared monospace size, not a Code Preview
    // setting: this page already *observed* `FontSizeManager` (that is how the
    // editor picks up a change made in Settings), it simply had no way to
    // change it from here. So the two buttons below are the same one-line
    // action `ConsoleController.zoomIn`/`zoomOut` already use, and persistence
    // comes free via `AppSettings.fontSize` - a second per-feature preference
    // would mean the terminals and the editor could disagree about "the
    // monospace size", which is exactly what `FontSizeManager` exists to stop.
    //
    // The tooltips name no keyboard shortcut, deliberately: the zoom keys
    // were View-menu items, and `fm/grandline-console-tabs-restore-tabmenu-fix`
    // removed that whole menu - nothing in `main.swift` binds either key any
    // more. (Console's own two zoom tooltips still promise them and are stale
    // for the same reason; left alone here rather than edited in passing.)
    /// E7: the shared stepper capsule, so Console and this page show the
    /// same zoom idiom (and a readout) instead of two bare glyph squares
    /// each.
    private lazy var zoomStepper = HelmZoomStepper()
    /// UI-47: the toolbar keeps Run, Format, the language and the view
    /// controls; Copy and Clear - one-off actions on the whole snippet - are
    /// in this menu rather than two more pills at the same weight as Run.
    private lazy var moreMenu = HelmOverflowMenu(items: [
        .init("Copy snippet", symbol: "doc.on.doc") { [weak self] in self?.copyTapped() },
        .init("Clear snippet", symbol: "eraser") { [weak self] in self?.clearTapped() },
    ], tooltip: "More - copy or clear this snippet")

    private let editorCard = NSView()
    /// M2: the scroll-edge hairline, driven by Monaco's own scroll position
    /// rather than by an `NSScrollView` this page does not have. Built in
    /// `loadView` once `editorCard` exists.
    private var scrollEdge: HelmScrollEdgeHairline?
    /// PERF-01: `lazy`, so the web view - its configuration, its content
    /// controller and its non-persistent data store - is allocated by
    /// `loadView`, its first real use, rather than when this controller is
    /// constructed. `activate()` already deferred loading content; this
    /// defers the object as well.
    private lazy var webView = CodePreviewWebView()
    private let overlay = NSView()
    /// R4-UI-09 (R2-UI-12): what the editor shows with no snippet open - an
    /// invitation, rather than an untitled `snippet-1.txt` the page made up and
    /// then marked unsaved before the captain had typed anything.
    ///
    /// FA-UX-08: one paste target and a row of starters, and nothing else -
    /// the toolbar, the tabs and the title row step out until there is a
    /// snippet for them to act on (`CodePreviewWorkbenchView.setEmpty`).
    private lazy var newSnippetInvitation = HelmButton(title: "Blank", variant: .secondary, size: .small,
                                                       symbol: "plus", target: self,
                                                       action: #selector(newSnippetTapped))
    private lazy var pasteInvitation = HelmButton(title: "Paste code", variant: .primary, size: .small,
                                                  symbol: "doc.on.clipboard", target: self,
                                                  action: #selector(pasteIntoNewSnippet))
    private lazy var starterButtons: [HelmButton] = Self.starters.enumerated().map { index, starter in
        let button = HelmButton(title: starter.title, variant: .secondary, size: .small, target: self,
                                action: #selector(starterTapped(_:)))
        button.tag = index
        button.accessibilityLabelOverride = "Start a \(starter.title) snippet"
        return button
    }
    private lazy var startState = HelmEmptyState(
        symbol: "chevron.left.forwardslash.chevron.right",
        title: "Paste code, or pick a starter",
        body: "The language is spotted as you paste. A snippet is saved on this Mac once it has something in it.",
        size: .standard, accessory: startAccessory,
        hue: RailDestination.codePreview.domainHue,
        artwork: RailDestination.codePreview.drillHeaderArtwork)
    private lazy var startAccessory: NSView = {
        let starters = NSStackView(views: starterButtons + [newSnippetInvitation])
        starters.orientation = .horizontal
        starters.spacing = HelmMetrics.s2
        let stack = NSStackView(views: [pasteInvitation, starters])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = HelmMetrics.s3
        stack.setAccessibilityElement(true)
        stack.setAccessibilityRole(.group)
        stack.setAccessibilityLabel("Start a snippet")
        return stack
    }()

    /// FA-UX-08's starters. HTML, which the review named, is not a language
    /// this page has, so YAML - the other file it is most often handed -
    /// takes its place.
    static let starters: [(title: String, language: String, content: String)] = [
        ("Python", "python", "print(\"Hello from Grand Line\")\n"),
        ("JavaScript", "javascript", "console.log(\"Hello from Grand Line\");\n"),
        ("Shell", "shell", "#!/bin/sh\necho \"Hello from Grand Line\"\n"),
        ("JSON", "json", "{\n  \"name\": \"example\"\n}\n"),
        ("YAML", "yaml", "name: example\n"),
    ]
    private var overlayState: HelmEmptyState?

    private lazy var runButton = HelmPageToolbar.labeledButton(
        symbol: "play.fill", title: "Run",
        tooltip: "Run this snippet in a sandboxed temp directory (\u{2318}R)",
        target: self, action: #selector(runTapped))
    private lazy var formatButton = HelmPageToolbar.labeledButton(
        symbol: "text.alignleft", title: "Format",
        tooltip: "Format this snippet with the formatter installed for its language",
        target: self, action: #selector(formatTapped))
    private lazy var runnersButton = HelmPageToolbar.iconButton(
        symbol: "cpu", tooltip: "Which runners and formatters this machine has",
        target: self, action: #selector(runnersTapped))
    /// Retained rather than local, so `AppLockGate` can find it: GL-09 / audit
    /// §5.1(b) - a popover left open when the app lock fires stays readable and
    /// interactive *above* the lock overlay unless the gate can close it, and
    /// `LockGateCoverageSelfTest` fails the run on an unregistered one.
    private var runnersPopover: NSPopover?
    private let outputPane = CodeRunOutputPane()
    private var outputPaneHeight: NSLayoutConstraint?
    private var outputPaneTopGap: NSLayoutConstraint?
    /// The status bar hangs off the pane when it is showing and off the editor
    /// card when it is not - see `renderPane` for why swapping the constraint
    /// is the only shape that works here.
    private var statusBarBelowPane: NSLayoutConstraint?
    private var statusBarBelowEditor: NSLayoutConstraint?

    private let statusBar = NSView()
    private let statusSeparator = NSView()
    private var statusLeading: NSStackView!
    private var statusTrailing: NSStackView!
    /// The sidebar layout's indentation reading ("Spaces: 2") - Monaco's own
    /// per-model value, which may have been detected from the text.
    private let indentLabel = NSTextField(labelWithString: "")
    private let cursorLabel = NSTextField(labelWithString: "")
    private let languageLabel = NSTextField(labelWithString: "")
    private let encodingLabel = NSTextField(labelWithString: "UTF-8")
    private let syncLabel = NSTextField(labelWithString: "")

    private var wrapOn = false
    private var themeObservation: ThemeObservation?
    private var fontObservation: FontSizeObservation?

    // MARK: Run and format (F11)

    private let runner = CodeRunner()
    /// Live only while a run is in flight - this is what Stop cancels, and
    /// what makes a second Run while one is running impossible.
    private var activeRun: SubprocessCancellation?
    /// Which snippet the pane is showing, keyed by snippet. A run belongs to
    /// the tab it was started from, so switching tabs shows that tab's own last
    /// output rather than the neighbour's - the same per-tab independence the
    /// editor's models already have.
    private var paneStates: [String: CodeRunPaneState] = [:]
    /// True while a format is in flight, so the button cannot be pressed twice
    /// and apply an older result over a newer one.
    private var isFormatting = false

    // MARK: The sidebar layout (Workbench > Code)

    /// Built once, by `buildSidebarPresentation()`, at the end of `loadView`.
    /// See `CodePreviewWorkbench.swift` for the layout.
    private var workbench: CodePreviewWorkbenchView?
    private let dock = CodeRunResultsDock()
    private lazy var titleRow = CodePreviewEditorTitleRow(trailing: [expandButton, editorMoreMenu.button])
    private let runStatus = CodePreviewRunStatus()
    private let syncFooter = CodePreviewSyncFooter()
    private let runConfigurationCard = CodePreviewInspectorCard(title: "Run configuration")
    private let scriptChecksCard = CodePreviewInspectorCard(title: "Script checks")
    private let editorPreferencesCard = CodePreviewInspectorCard(title: "Editor preferences")
    /// UX-21: the three cards of fixed facts, in the shell's inspector on
    /// request rather than in a column beside the editor.
    private lazy var factsView: NSStackView = {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s2 + 2
        // The cards keep the pane's gutter on both sides.
        stack.edgeInsets = NSEdgeInsets(top: 0, left: HelmMetrics.s3, bottom: HelmMetrics.s3, right: HelmMetrics.s3)
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()
    /// UX-21: the toolbar's one shield chip, which says the run is sandboxed
    /// and opens the facts.
    private(set) lazy var sandboxChip: HelmButton = {
        let chip = HelmButton(title: "", variant: .secondary, size: .small, symbol: "checkmark.shield.fill",
                              target: self, action: #selector(sandboxChipTapped))
        // Gotcha (13): below the window's stay-put priority, so the chip
        // gives way on a narrowing page rather than holding the window open.
        chip.setContentHuggingPriority(.required, for: .horizontal)
        chip.setContentCompressionResistancePriority(HelmDaylightPriority.columnHug, for: .horizontal)
        return chip
    }()
    var onInspectorContentChanged: (() -> Void)?
    var onShowInspector: (() -> Void)?
    /// UX-21: the chip asked for the facts.
    private var factsRequested = false
    /// FA-UI-05: Run and the chip are in their short words
    /// (`setToolbarCompact`).
    private var toolbarCompact = false
    private lazy var undoButton = HelmPageToolbar.iconButton(
        symbol: "arrow.uturn.backward", tooltip: "Undo (\u{2318}Z)",
        target: self, action: #selector(undoTapped))
    private lazy var redoButton = HelmPageToolbar.iconButton(
        symbol: "arrow.uturn.forward", tooltip: "Redo (\u{21E7}\u{2318}Z)",
        target: self, action: #selector(redoTapped))
    private lazy var expandButton = HelmPageToolbar.iconButton(
        symbol: "arrow.up.left.and.arrow.down.right",
        tooltip: "Expand the editor - hide the snippet list and the side cards",
        target: self, action: #selector(toggleExpandTapped))
    private lazy var newSnippetAction = CodePreviewQuickActionButton(
        title: "New snippet", symbol: "plus", shortcut: "\u{2318}N",
        tooltip: "Open a new, empty snippet (\u{2318}N)") { [weak self] in self?.newSnippetTapped() }
    private lazy var importAction = CodePreviewQuickActionButton(
        title: "Import file\u{2026}", symbol: "square.and.arrow.down", shortcut: nil,
        tooltip: "Open a text file from this Mac as a new snippet - the same as dropping it on the page") { [weak self] in
        self?.importFileTapped()
    }
    /// The title row's More menu. In the sidebar layout it carries what the
    /// floating bar's toolbar shows as buttons (Find, wrap, the runners list)
    /// plus the snippet's own verbs, so nothing the old cluster reached is
    /// lost when the window toolbar stops carrying it.
    private lazy var editorMoreMenu = HelmOverflowMenu(items: [
        .init("Find in snippet (\u{2318}F)", symbol: "magnifyingglass") { [weak self] in self?.showFind() },
        // FA-UI-05: the toolbar's Format gives way in a narrow window, and
        // is here at any width.
        .init("Format snippet", symbol: "curlybraces",
              isEnabled: { [weak self] in self?.formatButton.isEnabled ?? false }) { [weak self] in self?.formatTapped() },
        .init(title: { [weak self] in (self?.wrapOn ?? false) ? "Turn word wrap off" : "Turn word wrap on" },
              symbol: "text.alignleft") { [weak self] in self?.toggleWrapTapped() },
        .init("Rename snippet", symbol: "pencil") { [weak self] in
            guard let self, let key = self.currentKey else { return }
            self.beginRenameFromSidebar(key: key)
        },
        .init("Duplicate snippet", symbol: "plus.square.on.square") { [weak self] in
            guard let self, let key = self.currentKey else { return }
            self.duplicateTab(key: key)
        },
        .init("Copy snippet", symbol: "doc.on.doc") { [weak self] in self?.copyTapped() },
        .init("Clear snippet", symbol: "eraser") { [weak self] in self?.clearTapped() },
        .init("Close snippet", symbol: "xmark") { [weak self] in
            guard let self, let key = self.currentKey else { return }
            self.closeTab(key: key)
        },
        .init(title: { [weak self] in
            "Show in Finder (\(self.map { Self.folderDisplay($0.store.root.path) } ?? ""))"
        }, symbol: "folder") { [weak self] in self?.showInFinder() },
        .init("Runners and formatters\u{2026}", symbol: "cpu",
              isEnabled: { [weak self] in self?.runner.isWarm ?? false }) { [weak self] in self?.runnersTapped() },
    ], tooltip: "More - find, word wrap, rename, copy, clear or close this snippet")
    /// The last syntax check, and what it was about - so a result that lands
    /// after the captain typed on, or moved to another tab, is not shown
    /// against text it never read.
    private var syntaxResult: (key: String, content: String, language: String, check: CodeSyntaxCheck)?
    private var syntaxGeneration = 0
    /// What Monaco reports it is drawing with (`editorInfo`), for the
    /// Editor preferences card. `nil` until the page has answered.
    private var editorFontFamily: String?
    private var editorLineNumbers: Bool?

    /// A file tab's widest, before its name truncates in the middle.
    private static let fileTabMaximumWidth: CGFloat = 200

    private static let cardInset: CGFloat = HelmMetrics.s3
    private static let statusBarHeight: CGFloat = 26
    /// The tab strip's height inside the 44pt toolbar: a 28pt chip plus room
    /// for its focus ring above and below.
    /// See `buildTabStrip`: below a chip label's own compression resistance.
    private static let tabStripFitPriority = NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.defaultLow.rawValue - 50)
    private static let tabStripHeight: CGFloat = HelmPageToolbar.iconButtonSide + 2 * HelmMetrics.s1

    // MARK: Init

    init(store: CodePreviewStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Drill header (Daylight §6.4)

    var onDrillSubtitleChanged: (() -> Void)?

    /// Empty in both layouts. The floating bar keeps the cluster in the
    /// page's own toolbar row (see the file header; Console makes the same
    /// call). The sidebar layout used to hand it to the window toolbar
    /// (R2-UX-06); the captain's reviewed Workbench concept puts the page's
    /// tools in the page's own toolbar card instead, and leaves the window
    /// toolbar with only the shell's global items.
    var drillHeaderActions: [NSView] { [] }

    /// The cluster, in the reviewed mockup's order.
    private var pageActionViews: [NSView] {
        [runnersButton, formatButton, runButton, languagePicker, findButton, wrapButton, zoomStepper, moreMenu.button]
    }

    var drillHeaderSubtitle: String? {
        if let lastError { return lastError }
        if !CodePreviewAssets.isAvailable { return "The Monaco bundle is missing" }
        // S18: the line keeps the page's summary while the editor loads; the
        // loading phrase lives under the skeleton.
        // FA-UX-03: where the snippets are saved is the header's sync chip,
        // so while the editor loads the line has nothing of its own to say.
        guard webView.isReady else { return nil }
        let count = open.count
        return count == 1 ? "1 snippet" : "\(count) snippets"
    }

    /// The status bar's sync label and the snippet list's footer, in the
    /// header chip's own words (FA-UX-03), so the three cannot disagree.
    private var syncLook: SyncChipLook? { workspaceSyncLook }

    // MARK: Lifecycle

    override func loadView() {
        // FA-UX-06: a snippet back from the Trash opens again.
        TrashRestorer.observeRestores(owner: self, of: [.snippet]) { [weak self] _, result in self?.showRestoredSnippet(result) }
        // UX11: the page's own root accepts a dropped file, so a captain can
        // drag a file onto the page from anywhere on it rather than hunting
        // for a well. A `WKWebView` swallows its own drags, so the editor
        // rectangle itself is not a drop target - dropping onto the toolbar,
        // the status bar or the page's margins is what works, which is why the
        // highlight is drawn around the whole page rather than around a zone.
        let root = CodePreviewDropView(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
        root.onDropFiles = { [weak self] urls in self?.openDroppedFiles(urls) }
        root.wantsLayer = true
        view = root

        buildToolbar(in: root)
        buildEditor(in: root)
        buildOutputPane(in: root)
        buildStatusBar(in: root)
        buildStatusBarPlacement()
        buildSidebar(in: root)

        webView.onReady = { [weak self] in self?.editorBecameReady() }
        webView.onPageError = { [weak self] message in self?.report(error: message) }
        webView.onSnippetChanged = { [weak self] key, content in self?.snippetChanged(key: key, content: content) }
        webView.onCursorMoved = { [weak self] cursor in
            self?.cursor = cursor
            self?.refreshStatusBar()
        }
        webView.onEditPending = { [weak self] key in self?.editPending(key: key) }
        webView.onHistoryChanged = { [weak self] canUndo, canRedo in
            self?.undoButton.isEnabled = canUndo
            self?.redoButton.isEnabled = canRedo
        }

        themeObservation = ThemeManager.shared.observe { [weak self] theme in
            self?.theme = theme
            self?.applyTheme()
        }
        // The editor's font size follows the app's own monospace size, like
        // every other code surface here (`ToolInstance.codeEditor`, the
        // terminals) - one setting, one place to change it.
        fontObservation = FontSizeManager.shared.observe { [weak self] size in
            self?.pushFontSize(size)
            self?.refreshEditorInfo()
        }

        store.gitSync?.observeStatus { [weak self] status in
            guard let self else { return }
            self.syncStatus = status
            self.refreshStatusBar()
            self.refreshSyncFooter()
            self.onDrillSubtitleChanged?()
            // A status change is the one signal this page gets that the git
            // working tree moved - which on a fresh machine is when the
            // captain's snippets first exist at all.
            self.retryRestoreIfCloneArrivedLate()
        }

        // The page is only loaded here, on the destination's first mount, and
        // never restarted afterwards - so a session that never opens Code
        // Preview never starts a web content process at all.
        if webView.activate() {
            showLoading(island: .editor,
                        caption: "Loading Monaco from this machine \u{00B7} nothing is fetched from the network")
        } else {
            showOverlay(symbol: "exclamationmark.triangle",
                        title: "No editor bundle",
                        body: CodePreviewAssets.missingBundleMessage)
            for control in [plusButton, findButton, wrapButton, moreMenu.button,
                            runButton, formatButton, runnersButton] {
                control.isEnabled = false
            }
            languagePicker.isEnabled = false
        }
        rebuildLanguagePicker()
        applyTheme()
        refreshStatusBar()
        refreshRunControls()

        // P-03 of the 2026-11-25 review: the sidebar is the only layout, so
        // the page builds its sidebar presentation as part of loading.
        buildSidebarPresentation()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // Both halves of the gate re-derive themselves from live state, so a
        // visit only ever corrects a stale reading.
        webView.refreshDisplayGating()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        // Belt and braces alongside `suspend()`, which already flushes: this
        // fires on the way *out* of the destination even in the cases where
        // the gate has not yet noticed the view is hidden.
        flushPendingEdits()
    }

    /// How long the quit path may wait for the page's own debounced edit to
    /// come back over the bridge. Sized off the page's `CHANGE_DEBOUNCE_MS`
    /// (500ms) plus room for one `WKWebView` round trip - long enough that the
    /// keystrokes this exists to save actually arrive, short enough to be
    /// invisible on ⌘Q.
    static let terminateEditFlushBudget: TimeInterval = 1.0

    /// Called by the app delegate on quit, so the last few keystrokes before
    /// ⌘Q are written and committed like every other edit (audit 2 §6.8 /
    /// §2.8 - this method had *zero* callers until then, which is why the
    /// promise in this comment was not true).
    ///
    /// The ordering is the whole point and is why this cannot just be two
    /// fire-and-forget calls. A pending edit lives only in the page's own JS
    /// debounce until `flush` posts it back over the bridge, and that reply is
    /// what runs `snippetChanged` -> `store.save` -> `markDirty()`. So the git
    /// flush has to happen *after* the bridge round trip has landed, or it
    /// commits a working tree that does not yet contain the very keystrokes
    /// this method exists to save.
    func shutdown(deadline: DispatchTime) {
        flushPendingEdits(waitingUpTo: Self.terminateEditFlushBudget)
        // Never `commitAndPushNow()` directly - see
        // `CodePreviewGitSync.flushForTerminationNow()` for why (it is §4.3's
        // fix, applied to this store as its call site finally appeared).
        store.gitSync?.flushForTerminationNow(deadline: deadline)
    }

    /// Posts whatever the page still has debounced.
    ///
    /// `wait` is `nil` everywhere except the quit path: while the app is still
    /// running the reply lands on its own a moment later and the write
    /// happens then, which is all `viewWillDisappear`/`suspend()` need. On
    /// quit there is no "a moment later", so the caller has to hold the
    /// process open for the round trip.
    ///
    /// Held by pumping the main run loop rather than blocking it: the reply
    /// arrives as a `WKScriptMessageHandler` callback delivered *on* the main
    /// queue, so a `DispatchSemaphore.wait()` here would deadlock against the
    /// very thing it is waiting for. `applicationWillTerminate` is a
    /// synchronous last-chance hook, which is exactly the situation this is
    /// for. The bound is what keeps a wedged or never-loaded page from
    /// blocking the quit at all, and anything it abandons is only the last
    /// sub-second of typing - every earlier edit is already on disk.
    private func flushPendingEdits(waitingUpTo wait: TimeInterval? = nil) {
        guard webView.isReady else { return }
        guard let wait else {
            webView.call("flush")
            return
        }
        var landed = false
        webView.call("flush") { _ in landed = true }
        let deadline = Date().addingTimeInterval(wait)
        while !landed, Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        if !landed {
            AppLog.lifecycle.info("""
                code preview: the page did not acknowledge its quit-time edit flush within \
                \(wait, privacy: .public)s - letting the app quit; every edit older than the \
                page's own debounce is already on disk
                """)
        }
    }

    // MARK: Building

    private func buildToolbar(in root: NSView) {
        root.addSubview(toolbar)

        tabsStack.orientation = .horizontal
        tabsStack.spacing = 4
        tabsStack.alignment = .centerY
        tabsStack.translatesAutoresizingMaskIntoConstraints = false
        buildTabStrip()
        toolbar.setLeading(tabStrip)

        languagePicker.translatesAutoresizingMaskIntoConstraints = false
        languagePicker.target = self
        languagePicker.action = #selector(languagePicked)
        languagePicker.toolTip = "The language this snippet is highlighted as"
        // Wide enough for the longest entry ("HCL / Terraform") without the
        // popup resizing as the selection changes, which reads as the toolbar
        // twitching every time a language is detected.
        languagePicker.widthAnchor.constraint(equalToConstant: 150).isActive = true

        // F11's two verbs lead the action cluster, and the reviewed mockup's
        // order is kept (Format, then Run): Run is the one the captain reaches
        // for, so it sits closest to the utilities it is not one of.
        // `runnersButton` is the mockup's "Runners found" sidebar list, which
        // this page has nowhere to put - it has tab chips where the mockup
        // drew a snippet sidebar - so the same information is one click away
        // in a popover rather than permanently occupying 180pt of editor.
        toolbar.setTrailing(HelmPageToolbar.group(pageActionViews))

        NSLayoutConstraint.activate([
            toolbar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            toolbar.topAnchor.constraint(equalTo: root.topAnchor),
        ])
    }

    /// The toolbar's leading slot: the column toggle, the scrolling tabs and
    /// the `+`, in that order.
    ///
    /// The strip asks to be as wide as its tabs, and the toolbar's own
    /// required clearance against the action cluster is what stops it - so
    /// with a few tabs the `+` sits right after the last one, exactly where it
    /// always was, and with many the strip scrolls. Nothing here is above 500,
    /// so a long row of tabs can never widen the window (gotcha (13)).
    ///
    /// **That preference sits below `.defaultLow` (250), on purpose.** A
    /// chip's label is compressible at 250, so at anything higher Auto Layout
    /// satisfies "strip as wide as its tabs" the cheap way - by crushing every
    /// chip to an empty pill until the tabs fit - instead of scrolling.
    /// Measured exactly that way at 499 in a real render with 25 tabs open.
    private func buildTabStrip() {
        tabStrip.translatesAutoresizingMaskIntoConstraints = false
        tabsDocument.translatesAutoresizingMaskIntoConstraints = false
        tabsDocument.addSubview(tabsStack)

        tabScroll.translatesAutoresizingMaskIntoConstraints = false
        tabScroll.drawsBackground = false
        tabScroll.hasHorizontalScroller = false
        tabScroll.hasVerticalScroller = false
        tabScroll.verticalScrollElasticity = .none
        tabScroll.horizontalScrollElasticity = .allowed
        tabScroll.documentView = tabsDocument
        tabScroll.setAccessibilityLabel("Open snippet tabs")

        sidebarButton.setAccessibilityLabel("Show or hide the snippet list")
        for view in [sidebarButton, tabScroll, plusButton] as [NSView] { tabStrip.addSubview(view) }

        let fitTabs = tabScroll.widthAnchor.constraint(equalTo: tabsDocument.widthAnchor)
        fitTabs.priority = Self.tabStripFitPriority
        NSLayoutConstraint.activate([
            sidebarButton.leadingAnchor.constraint(equalTo: tabStrip.leadingAnchor),
            sidebarButton.centerYAnchor.constraint(equalTo: tabStrip.centerYAnchor),

            tabScroll.leadingAnchor.constraint(equalTo: sidebarButton.trailingAnchor, constant: HelmMetrics.s2),
            tabScroll.topAnchor.constraint(equalTo: tabStrip.topAnchor),
            tabScroll.bottomAnchor.constraint(equalTo: tabStrip.bottomAnchor),
            // Room for a chip's focus ring above and below its 28pt body.
            tabScroll.heightAnchor.constraint(equalToConstant: Self.tabStripHeight),
            fitTabs,

            plusButton.leadingAnchor.constraint(equalTo: tabScroll.trailingAnchor, constant: 4),
            plusButton.trailingAnchor.constraint(equalTo: tabStrip.trailingAnchor),
            plusButton.centerYAnchor.constraint(equalTo: tabStrip.centerYAnchor),

            // The document is as wide as its tabs and as tall as the clip view
            // (gotcha (4): pinned to the clip view, on the axis that does not
            // scroll).
            tabsDocument.heightAnchor.constraint(equalTo: tabScroll.contentView.heightAnchor),
            tabsStack.leadingAnchor.constraint(equalTo: tabsDocument.leadingAnchor, constant: 2),
            tabsStack.trailingAnchor.constraint(equalTo: tabsDocument.trailingAnchor, constant: -2),
            tabsStack.centerYAnchor.constraint(equalTo: tabsDocument.centerYAnchor),
        ])
        // Nothing may scroll the strip vertically, and its document starts at
        // the clip view's top-left rather than wherever the first layout pass
        // left it.
        tabsDocument.topAnchor.constraint(equalTo: tabScroll.contentView.topAnchor).isActive = true
    }

    /// The left column, its resize handle, and the editor's two alternative
    /// leading edges. Built last so every view it ties to already exists.
    private func buildSidebar(in root: NSView) {
        root.addSubview(sidebar)
        root.addSubview(resizeHandle)

        sidebar.onOpen = { [weak self] key in self?.select(key: key) }
        sidebar.onClose = { [weak self] key in self?.closeTab(key: key) }
        sidebar.onDuplicate = { [weak self] key in self?.duplicateTab(key: key) }
        sidebar.onRename = { [weak self] key in self?.beginRenameFromSidebar(key: key) }
        sidebar.onDismissKeyboardFocus = { [weak self] in self?.focusEditor() }

        resizeHandle.currentWidth = { [weak self] in self?.sidebarWidth.constant ?? 0 }
        resizeHandle.onResize = { [weak self] width in self?.setSidebarWidth(width, remember: false) }
        resizeHandle.onResizeEnded = { [weak self] width in self?.setSidebarWidth(width, remember: true) }
        resizeHandle.onReset = { [weak self] in
            self?.setSidebarWidth(CodePreviewSidebarPreferences.defaultWidth, remember: true)
        }

        sidebarWidth = sidebar.widthAnchor.constraint(equalToConstant: CodePreviewSidebarPreferences.width())
        sidebarWidth.priority = HelmDaylightPriority.contentTie
        editorBesideSidebar = editorCard.leadingAnchor.constraint(equalTo: resizeHandle.trailingAnchor)
        editorAtPageEdge = editorCard.leadingAnchor.constraint(equalTo: root.leadingAnchor,
                                                               constant: Self.cardInset)
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.cardInset),
            sidebar.topAnchor.constraint(equalTo: editorCard.topAnchor),
            // Gotcha (16): the column's height is tied to the page, not left
            // to its content - it runs from under the toolbar to the status
            // bar, past the output pane, the way VS Code's Explorer does.
            sidebar.bottomAnchor.constraint(equalTo: statusBar.topAnchor, constant: -Self.cardInset),
            sidebarWidth,

            resizeHandle.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            resizeHandle.topAnchor.constraint(equalTo: sidebar.topAnchor),
            resizeHandle.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor),
            resizeHandle.widthAnchor.constraint(equalToConstant: Self.cardInset),
        ])
        applySidebarVisibility()
    }

    private func buildEditor(in root: NSView) {
        editorCard.translatesAutoresizingMaskIntoConstraints = false
        editorCard.wantsLayer = true
        editorCard.layer?.masksToBounds = true
        root.addSubview(editorCard)
        editorCard.addSubview(webView)

        startState.translatesAutoresizingMaskIntoConstraints = false
        startState.wantsLayer = true
        startState.isHidden = true
        editorCard.addSubview(startState)
        overlay.translatesAutoresizingMaskIntoConstraints = false
        editorCard.addSubview(overlay)

        // M2 (§3M): the same hairline every native page gets, at the one
        // boundary this page's content genuinely slides under.
        //
        // **Why the card's top edge and not the app's floating bar.** A3's
        // shell-level edge is deliberately withheld from a page whose own top
        // is a static strip - `ScrollEdgeObserver`'s header lists Console,
        // Tools and Docs by name for exactly this - and this page's top is a
        // `HelmPageToolbar` that never moves. What scrolls under it is the
        // editor, so the boundary is the card's own top edge, which is the
        // treatment D5(a) gives a card-hosted list. Adding it to the bar instead would draw a line
        // at an edge nothing passes.
        scrollEdge = HelmScrollEdgeHairline(atTopOf: editorCard, in: editorCard)
        webView.onScrolledAwayFromTop = { [weak self] scrolled in
            self?.scrollEdge?.setScrolled(scrolled)
        }

        NSLayoutConstraint.activate([
            // The leading edge is one of the two `buildSidebar` owns and
            // swaps as the snippet list shows and hides.
            editorCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.cardInset),
            editorCard.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: Self.cardInset),

            webView.leadingAnchor.constraint(equalTo: editorCard.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: editorCard.trailingAnchor),
            webView.topAnchor.constraint(equalTo: editorCard.topAnchor),
            webView.bottomAnchor.constraint(equalTo: editorCard.bottomAnchor),

            overlay.leadingAnchor.constraint(equalTo: editorCard.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: editorCard.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: editorCard.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: editorCard.bottomAnchor),

            startState.leadingAnchor.constraint(equalTo: editorCard.leadingAnchor),
            startState.trailingAnchor.constraint(equalTo: editorCard.trailingAnchor),
            startState.topAnchor.constraint(equalTo: editorCard.topAnchor),
            startState.bottomAnchor.constraint(equalTo: editorCard.bottomAnchor),
        ])
    }

    /// Shown exactly while no snippet is open, and the workbench's tools
    /// with it hidden (FA-UX-08).
    private func refreshStartState() {
        startState.isHidden = !open.isEmpty
        workbench?.setEmpty(open.isEmpty)
        if workbench != nil {
            for label in [cursorLabel, languageLabel, encodingLabel] { label.isHidden = open.isEmpty }
            if open.isEmpty { indentLabel.isHidden = true }
        }
    }

    // MARK: Starting a snippet (FA-UX-08)

    /// The empty page's paste target: what is on the clipboard becomes a
    /// new snippet, named and given a language the way a paste into an
    /// open one is. A secret copied from the vault is refused - a snippet is
    /// a file that git sync carries, and `isConcealed` is asked before the
    /// string is read.
    /// Where the empty page's paste reads from: the general pasteboard, or
    /// a suite's own named one so a run never reads or writes the captain's.
    var pasteSource: NSPasteboard = .general

    @objc private func pasteIntoNewSnippet() {
        let board = pasteSource
        guard !CredentialVaultClipboard.isConcealed(board) else {
            Toast.show(in: view, message: "That is a secret, so it was not pasted into a snippet", kind: .warning)
            return
        }
        guard let text = board.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            Toast.show(in: view, message: "There is no text on the clipboard to paste", kind: .warning)
            return
        }
        startSnippet(content: text, language: nil)
    }

    @objc private func starterTapped(_ sender: HelmButton) {
        guard Self.starters.indices.contains(sender.tag) else { return }
        let starter = Self.starters[sender.tag]
        startSnippet(content: starter.content, language: CodePreviewLanguage.named(starter.language))
    }

    /// Edit > Paste with no snippet open lands in a new one. With a snippet
    /// open the editor takes the paste itself and this is never reached.
    @objc func paste(_ sender: Any?) {
        guard hasNoSnippetOpen else { return }
        pasteIntoNewSnippet()
    }

    var hasNoSnippetOpen: Bool { open.isEmpty }

    /// A new tab holding `content`, written the way a typed edit is. A
    /// starter's language is the captain's pick; a paste's is detected.
    private func startSnippet(content: String, language: CodePreviewLanguage?) {
        var name = nextUntitledName()
        if let language { name = uniqueName(CodePreviewLanguage.filename(name, as: language), excluding: "") }
        let snippet = addTab(name: name, content: content, persisted: false, select: true)
        if language != nil { snippet.languageOverridden = true }
        snippetChanged(key: snippet.key, content: content)
        onDrillSubtitleChanged?()
        webView.call("focusEditor")
    }

    /// The bottom pane (F11).
    ///
    /// **Hiding it is not enough, and neither is collapsing its height** -
    /// both were measured, in that order, by the suite that now guards this.
    ///
    /// AppKit gotchas (11) and (15): a hidden `NSView` participates in Auto
    /// Layout exactly as much as a visible one, so `isHidden = true` alone left
    /// the editor 188pt shorter with nothing to show for it. Collapsing the
    /// height constraint is not enough either, and this is the part that is
    /// easy to get wrong: the pane's own header row is a real 28pt button row
    /// with required constraints, so a **`height == 0` at `contentTie` (499)
    /// loses to its own content** and the pane still resolves to 45pt -
    /// measured exactly that way (the editor gave up 155pt where 200 was
    /// expected). Raising that constraint above 499 is not the fix either;
    /// gotcha (13) is about what a content constraint above 500 does to the
    /// captain's window.
    ///
    /// So the status bar's own top constraint is what moves: it hangs off the
    /// **pane** while the pane is showing and off the **editor card** while it
    /// is not, and nothing then derives from a hidden pane's height at all.
    /// The hidden state reproduces the page's pre-F11 geometry exactly, which
    /// `CodeRunnerViewSelfTest` asserts to the point.
    private func buildOutputPane(in root: NSView) {
        root.addSubview(outputPane)
        AppLockGate.shared.registerLockDismissiblePopover(owner: self) { [weak self] in self?.runnersPopover }
        outputPane.onStop = { [weak self] in self?.stopRun() }
        outputPane.onCopy = { [weak self] in self?.copyOutput() }
        outputPane.onClear = { [weak self] in self?.clearOutput() }

        let height = outputPane.heightAnchor.constraint(equalToConstant: 0)
        // Below `NSLayoutPriorityWindowSizeStayPut` (500), per gotcha (13):
        // anything above it can resize the captain's whole window, and this
        // page is mounted for the process's life whether or not it is showing.
        height.priority = HelmDaylightPriority.contentTie
        height.isActive = true
        outputPaneHeight = height

        // Always active, so a hidden pane still has a defined vertical
        // position and Auto Layout has nothing to call ambiguous.
        let gap = outputPane.topAnchor.constraint(equalTo: editorCard.bottomAnchor,
                                                  constant: Self.cardInset)
        gap.isActive = true
        outputPaneTopGap = gap

        NSLayoutConstraint.activate([
            // Under the editor, not under the snippet list: the column runs
            // the page's full height, so the pane follows the editor's own
            // leading edge whichever of its two it is on.
            outputPane.leadingAnchor.constraint(equalTo: editorCard.leadingAnchor),
            outputPane.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.cardInset),
        ])
    }

    /// The status bar's two alternative top constraints. Built after both the
    /// pane and the status bar exist, and only one is ever active.
    private func buildStatusBarPlacement() {
        statusBarBelowEditor = statusBar.topAnchor.constraint(
            equalTo: editorCard.bottomAnchor, constant: Self.cardInset)
        statusBarBelowPane = statusBar.topAnchor.constraint(
            equalTo: outputPane.bottomAnchor, constant: Self.cardInset)
        statusBarBelowEditor?.isActive = true
    }

    private func buildStatusBar(in root: NSView) {
        statusBar.translatesAutoresizingMaskIntoConstraints = false
        statusBar.wantsLayer = true
        root.addSubview(statusBar)

        statusSeparator.translatesAutoresizingMaskIntoConstraints = false
        statusSeparator.wantsLayer = true
        statusBar.addSubview(statusSeparator)

        // Ln/Col leading; language, encoding and the sync state trailing -
        // VS Code's own arrangement, which is what the reviewed mockup shows.
        let leading = NSStackView(views: [cursorLabel])
        let trailing = NSStackView(views: [languageLabel, encodingLabel, syncLabel])
        statusLeading = leading
        statusTrailing = trailing
        for stack in [leading, trailing] {
            stack.orientation = .horizontal
            stack.alignment = .centerY
            stack.spacing = HelmMetrics.s3
            stack.translatesAutoresizingMaskIntoConstraints = false
            statusBar.addSubview(stack)
        }
        // The sync line is the one label here whose text length is
        // unbounded (a git error message), so it is the one allowed to
        // truncate rather than push its siblings out of the bar.
        syncLabel.lineBreakMode = .byTruncatingTail
        syncLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for label in [cursorLabel, languageLabel, encodingLabel] {
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
        }

        NSLayoutConstraint.activate([
            statusBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: Self.statusBarHeight),
            // Deliberately absent here: the status bar's top constraint is one
            // of the two `buildOutputPane` owns and swaps, because a page that
            // has never run anything must have exactly the geometry it had
            // before F11 existed.

            statusSeparator.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor),
            statusSeparator.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor),
            statusSeparator.topAnchor.constraint(equalTo: statusBar.topAnchor),
            statusSeparator.heightAnchor.constraint(equalToConstant: 1),

            leading.leadingAnchor.constraint(equalTo: statusBar.leadingAnchor,
                                             constant: HelmPageToolbar.leadingInset),
            leading.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            trailing.trailingAnchor.constraint(equalTo: statusBar.trailingAnchor,
                                               constant: -HelmPageToolbar.trailingInset),
            trailing.centerYAnchor.constraint(equalTo: statusBar.centerYAnchor),
            leading.trailingAnchor.constraint(lessThanOrEqualTo: trailing.leadingAnchor,
                                              constant: -HelmMetrics.s2),
        ])
    }

    // MARK: The editor coming up

    private func editorBecameReady() {
        hideOverlay()
        lastError = nil
        pushTheme()
        pushFontSize(FontSizeManager.shared.size)
        restoreSnippetsIfNeeded()
        refreshRunControls()
        refreshEditorInfo()
        // F11 / GL-12: asking "what interpreters and formatters does this
        // machine have" means resolving ~15 executables and running
        // `--version` on each, so it happens off the main thread and the two
        // buttons are re-derived when the answer lands. Started here rather
        // than in `loadView` for the same reason the page itself is: a session
        // that never opens Code Preview pays nothing.
        runner.warmUp { [weak self] in
            self?.refreshRunControls()
            self?.scheduleSyntaxCheck()
            self?.onDrillSubtitleChanged?()
        }
        onDrillSubtitleChanged?()
    }

    /// Reads every snippet off disk and opens one tab per file - the whole of
    /// "it is still there next time".
    ///
    /// Runs once in the ordinary case. A destination stays mounted for the
    /// process's life (`DestinationRegistry`), so re-reading on a later visit
    /// could only fight the captain's own in-memory edits - which is exactly
    /// why the one case that *does* re-read is guarded so tightly; see
    /// `retryRestoreIfCloneArrivedLate`.
    private func restoreSnippetsIfNeeded() {
        guard !hasRestored else { return }
        hasRestored = true
        isRestoring = true

        // Audit §6.6a: the captain's own tab order, not filename order - so
        // renaming a tab no longer moves it on the next launch.
        let saved = store.listInTabOrder()
        restoredCount = saved.count
        for snippet in saved {
            addTab(name: snippet.id, content: snippet.content, persisted: true, select: false)
        }
        // R4-UI-09 (R2-UI-12): a brand-new profile opens on an invitation, not
        // on an empty tab. That tab used to be made here to save one click,
        // and it read as a file called `snippet-1.txt` that already existed
        // and already had unsaved changes. New snippet makes the same tab, and
        // nothing is written to disk until it has content (`snippetChanged`).
        isRestoring = false
        refreshStartState()
        refreshTabBar()
        if let first = open.first { select(key: first.key) }
        onDrillSubtitleChanged?()
    }

    /// The one case where reading the folder a second time is right.
    ///
    /// `CodePreviewStore.init` kicks off `ShiftGitSync`'s clone asynchronously,
    /// so on a fresh machine - or any launch where the working tree is not
    /// there yet - the first restore can genuinely run against an empty
    /// directory and find nothing. Without this, the captain's snippets land
    /// on disk seconds later and the panel keeps showing one blank tab until
    /// the app is relaunched.
    ///
    /// Deliberately the narrowest possible retry: only when the first restore
    /// found **nothing**, only when the folder now has something, and only
    /// while every open tab is still an untouched placeholder. If the captain
    /// has typed a single character, this does nothing - re-reading over their
    /// work is a far worse failure than the blank panel it would be fixing.
    private func retryRestoreIfCloneArrivedLate() {
        guard hasRestored, restoredCount == 0 else { return }
        guard open.allSatisfy({ !$0.persisted && $0.content.isEmpty }) else { return }
        guard !store.names().isEmpty else { return }

        for snippet in open {
            webView.call("closeSnippet", payload: ["id": snippet.key])
        }
        open.removeAll()
        currentKey = nil
        hasRestored = false
        restoreSnippetsIfNeeded()
    }

    // MARK: Tabs

    @discardableResult
    private func addTab(name: String, content: String, persisted: Bool, select shouldSelect: Bool) -> OpenSnippet {
        let key = UUID().uuidString
        let chip = TabChipView(tabID: UUID(), name: name)
        // A long name truncates on the chip, so the whole of it is one hover
        // away (the chip's own label is tail-truncated at its 240pt cap).
        chip.toolTip = name
        chip.useFileNameTruncation(maximumWidth: Self.fileTabMaximumWidth)
        let snippet = OpenSnippet(key: key, name: name, content: content, persisted: persisted, chip: chip)

        chip.onSelect = { [weak self] in self?.select(key: key) }
        chip.onClose = { [weak self] in self?.closeTab(key: key) }
        chip.onDuplicate = { [weak self] in self?.duplicateTab(key: key) }
        chip.onRename = { [weak self] newName in self?.renameTab(key: key, to: newName) }

        open.append(snippet)
        refreshStartState()
        webView.call("openSnippet", payload: [
            "id": key,
            "language": snippet.language.id,
            "content": content,
            "select": shouldSelect,
        ])
        // The strip first, then the selection: selecting scrolls the new tab
        // into view, which needs it to be in the strip already. A restore
        // builds the strip once at the end instead of once per snippet.
        if !isRestoring { refreshTabBar() }
        if shouldSelect { select(key: key) }
        persistTabOrder()
        return snippet
    }

    private func select(key: String) {
        guard snippet(for: key) != nil else { return }
        currentKey = key
        webView.call("selectSnippet", payload: ["id": key])
        styleChips()
        rebuildLanguagePicker()
        refreshStatusBar()
        // F11: the pane belongs to a tab, so selecting one shows that tab's
        // own last run - never the neighbour's.
        renderPane()
        refreshRunControls()
        refreshSidebar()
        refreshTitleRow()
        scheduleSyntaxCheck()
        refreshEditorInfo()
        revealActiveSnippet()
    }

    /// Scrolls the active tab, and the active row, into view - however the
    /// snippet was chosen (a tab, a row, ⌘K, a drop, a new snippet).
    private func revealActiveSnippet() {
        guard let snippet = currentSnippet else { return }
        view.layoutSubtreeIfNeeded()
        snippet.chip.scrollToVisible(snippet.chip.bounds.insetBy(dx: -HelmMetrics.s2, dy: 0))
        sidebar.revealActiveRow()
    }

    private func closeTab(key: String) {
        guard let snippet = snippet(for: key) else { return }

        // Closing a tab genuinely deletes the snippet: tabs *are* the folder,
        // so a tab that closed without deleting would simply come back on the
        // next launch, which is worse than either honest answer.
        //
        // FA-UX-06: a saved snippet with something in it goes to the Trash
        // first, and the toast's Undo, ⌘Z and the Trash's Restore bring it
        // back as it was (GL-33). An empty or never-saved tab just closes.
        guard snippet.persisted, !snippet.content.isEmpty else {
            removeTab(key: key, deletingFile: snippet.persisted ? snippet.name : nil)
            return
        }
        let copy = TrashCopy(kind: .snippet, title: snippet.name, record: snippet.content, info: ["name": snippet.name])
        let store = self.store
        TrashFlow.moveToTrash(copy, in: view, stores: { .live { $0.code = store } }, delete: {
            removeTab(key: key, deletingFile: snippet.name)
            return true
        }, onRestore: {})
    }

    /// FA-UX-06: a snippet back from the Trash opens as a tab again, under
    /// the name it came back as (a name taken since gets the next free one).
    private func showRestoredSnippet(_ result: TrashRestoreResult) {
        guard isViewLoaded, case .restored(let name) = result,
              !open.contains(where: { $0.name == name }),
              let restored = store.list().first(where: { $0.id == name }) else { return }
        addTab(name: restored.id, content: restored.content, persisted: true, select: true)
        onDrillSubtitleChanged?()
    }

    /// Takes a tab away, and its file when `deletingFile` names it.
    private func removeTab(key: String, deletingFile name: String?) {
        open.removeAll { $0.key == key }
        // F11: a closed tab's output goes with it. Stop first if it is the one
        // running - a run whose tab is gone has nowhere to report.
        if currentKey == key, activeRun != nil { activeRun?.cancel() }
        paneStates.removeValue(forKey: key)
        webView.call("closeSnippet", payload: ["id": key])
        if let name { store.delete(name: name) }

        if currentKey == key { currentKey = nil }
        // The last tab closing leaves the invitation a fresh profile opens on
        // (R4-UI-09), rather than an untitled tab nobody asked for.
        if open.isEmpty {
            refreshStartState()
        } else if currentKey == nil, let first = open.first {
            select(key: first.key)
        }
        refreshTabBar()
        persistTabOrder()
        onDrillSubtitleChanged?()
    }

    private func duplicateTab(key: String) {
        guard let snippet = snippet(for: key) else { return }
        let copy = store.create(name: snippet.name, content: snippet.content)
        addTab(name: copy.id, content: snippet.content, persisted: true, select: true)
        onDrillSubtitleChanged?()
    }

    private func renameTab(key: String, to newName: String) {
        guard let snippet = snippet(for: key) else { return }
        let target = CodePreviewStore.sanitize(newName)
        guard !target.isEmpty, target != snippet.name else {
            // Put the chip back to the real name: the captain may have typed
            // something the store would have changed, and a chip showing a
            // name no file has is the start of the two-sources-of-truth bug.
            setName(snippet.name, for: snippet)
            return
        }
        let landed = snippet.persisted
            ? store.rename(from: snippet.name, to: target)
            : uniqueName(target, excluding: key)
        setName(landed, for: snippet)
        // The order file holds names, so a rename has to update it - and this
        // is the whole point of §6.6a: the tab keeps its slot instead of
        // jumping to wherever its new name sorts.
        persistTabOrder()
        // A rename can change the extension, which is what decides the
        // language - so re-push it, and stop auto-detecting for this snippet:
        // naming a file `.py` by hand is as deliberate a choice as picking
        // Python from the menu.
        if (target as NSString).pathExtension != "" { snippet.languageOverridden = true }
        webView.call("setLanguage", payload: ["id": key, "language": snippet.language.id])
        rebuildLanguagePicker()
        refreshStatusBar()
        onDrillSubtitleChanged?()
    }

    /// Record the current tab order (audit §6.6a).
    ///
    /// Only *persisted* snippets: a brand-new empty tab has no file yet, so
    /// naming it here would record an entry with nothing behind it - and,
    /// because `saveOrder` is a no-op when nothing changed, that also means
    /// opening a scratch tab never dirties the git subtree.
    ///
    /// Not called during restore: `addTab` runs once per snippet there, and
    /// each intermediate call would write a partial order.
    private func persistTabOrder() {
        guard !isRestoring else { return }
        store.saveOrder(open.filter(\.persisted).map(\.name))
    }

    private func refreshTabBar() {
        for v in tabsStack.arrangedSubviews {
            tabsStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        for snippet in open { tabsStack.addArrangedSubview(snippet.chip) }
        styleChips()
        refreshSidebar()
    }

    /// The one place a snippet's name changes on screen: the model, the chip,
    /// the chip's tooltip and the list row move together, so the tab and the
    /// row can never name one snippet two ways.
    private func setName(_ name: String, for snippet: OpenSnippet) {
        snippet.name = name
        snippet.chip.setName(name)
        snippet.chip.toolTip = name
        refreshSidebar()
        refreshTitleRow()
    }

    private func refreshSidebar() {
        let dirty = Set(open.filter(\.hasPendingEdit).map(\.key))
        sidebar.setEntries(open.map { CodePreviewFileEntry(key: $0.key, name: $0.name) },
                           activeKey: currentKey, dirtyKeys: dirty)
    }

    // MARK: Showing and hiding the snippet list

    /// The toolbar button.
    @objc private func toggleSidebarTapped() {
        setSidebarVisible(!sidebarVisible)
    }

    /// ⌘B, from the File menu. Showing the list from the keyboard also puts
    /// the caret in its filter, so "⌘B, type a few letters, Return" reaches
    /// any open snippet without the mouse; hiding it hands the keyboard back
    /// to the editor.
    func toggleSidebarFromMenu() {
        setSidebarVisible(!sidebarVisible)
        if sidebarVisible { sidebar.filterField.focusEditor() }
    }

    var isSidebarVisible: Bool { sidebarVisible }

    private func setSidebarVisible(_ visible: Bool) {
        let focusWasInside = sidebarHasKeyboardFocus
        sidebarVisible = visible
        CodePreviewSidebarPreferences.setVisible(visible)
        applySidebarVisibility()
        if !visible, focusWasInside { focusEditor() }
    }

    private var sidebarHasKeyboardFocus: Bool {
        guard let responder = view.window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: sidebar)
    }

    /// Hidden is hidden *and* out of the editor's way: the editor's leading
    /// edge moves to the page edge, so it takes the full width. Deactivate
    /// before activating - two active `editorCard.leading ==` ties are a
    /// required conflict (gotcha (13)'s silent resize).
    private func applySidebarVisibility() {
        if let workbench {
            workbench.setSnippetColumnWanted(sidebarVisible)
            sidebarButton.tint = sidebarVisible ? .accent : nil
            sidebarButton.toolTip = sidebarVisible
                ? "Hide the snippet list (\u{2318}B)"
                : "Show the snippet list (\u{2318}B)"
            view.layoutSubtreeIfNeeded()
            if sidebarVisible { sidebar.revealActiveRow() }
            return
        }
        sidebar.isHidden = !sidebarVisible
        resizeHandle.isHidden = !sidebarVisible
        if sidebarVisible {
            editorAtPageEdge.isActive = false
            editorBesideSidebar.isActive = true
        } else {
            editorBesideSidebar.isActive = false
            editorAtPageEdge.isActive = true
        }
        sidebarButton.tint = sidebarVisible ? .accent : nil
        sidebarButton.toolTip = sidebarVisible
            ? "Hide the snippet list (\u{2318}B)"
            : "Show the snippet list (\u{2318}B)"
        // Gotcha (14): a swapped tie is not re-derived until something asks.
        view.layoutSubtreeIfNeeded()
        if sidebarVisible { sidebar.revealActiveRow() }
    }

    private func setSidebarWidth(_ width: CGFloat, remember: Bool) {
        // The sidebar layout's column is a card at the concept's width, with
        // no drag handle; the remembered width belongs to the floating bar.
        guard workbench == nil else { return }
        let clamped = CodePreviewSidebarPreferences.clamp(width)
        sidebarWidth.constant = clamped
        if remember { CodePreviewSidebarPreferences.setWidth(clamped) }
        view.layoutSubtreeIfNeeded()
    }

    /// The list row's Rename: the tab chip owns inline renaming, so the row
    /// selects its snippet, brings the tab into view and starts the chip's
    /// own rename rather than growing a second rename field.
    private func beginRenameFromSidebar(key: String) {
        guard let snippet = snippet(for: key) else { return }
        select(key: key)
        snippet.chip.beginRename()
    }

    private func focusEditor() {
        view.window?.makeFirstResponder(webView)
        webView.call("focusEditor")
    }

    private func styleChips() {
        let accent = HelmTheme.nsColor(theme.accentHex)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = theme.isDaylight ? HelmTheme.mutedInk(theme) : ink.withAlphaComponent(0.55)
        let tint = accent.withAlphaComponent(theme.mode == .dark ? 0.20 : 0.14)
        for snippet in open {
            snippet.chip.applyStyle(selected: snippet.key == currentKey,
                                    accent: accent, muted: muted, tint: tint)
        }
    }

    /// A name no other open tab and no file on disk is already using.
    ///
    /// `CodePreviewStore.rename`/`create` already disambiguate against **disk**,
    /// which covers every snippet that has been written. It does not cover a
    /// tab that is open but still empty - and those are exactly the ones a
    /// captain renames before typing into. Two such tabs sharing a name is
    /// real data loss rather than a cosmetic clash: neither has a file yet, so
    /// nothing complains, and then the second one to receive content silently
    /// overwrites the first one's.
    private func uniqueName(_ target: String, excluding key: String) -> String {
        var taken = Set(store.names())
        taken.formUnion(open.filter { $0.key != key }.map(\.name))
        guard taken.contains(target) else { return target }
        let ns = target as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension
        var n = 2
        while true {
            let candidate = ext.isEmpty ? "\(base)-\(n)" : "\(base)-\(n).\(ext)"
            if !taken.contains(candidate) { return candidate }
            n += 1
        }
    }

    /// The store's own next free name, told about the tabs this controller has
    /// open but has not written yet - see `CodePreviewStore.nextUntitledName`
    /// for why the disk alone is not enough.
    private func nextUntitledName() -> String {
        store.nextUntitledName(avoiding: Set(open.map(\.name)))
    }

    private func snippet(for key: String) -> OpenSnippet? {
        open.first { $0.key == key }
    }

    private var currentSnippet: OpenSnippet? {
        currentKey.flatMap { snippet(for: $0) }
    }

    // MARK: Edits

    /// The page's debounced "this snippet changed" message - the one path from
    /// a keystroke to the disk, and to git.
    private func snippetChanged(key: String, content: String) {
        // R4-ARCH-01: the open snippets are this side's. A change for one it
        // does not hold is the page's report, not a reason to create one.
        guard let snippet = snippet(for: key) else {
            AppLog.ui.info("code preview: the page reported an edit to \(key, privacy: .public), which is not open - dropped")
            return
        }
        snippet.content = content
        // The edit has reached this side. Whether it is then written (an
        // empty scratch tab deliberately is not) is this method's decision,
        // and either way nothing is waiting in the page any more.
        clearPendingEdit(snippet)
        defer {
            refreshInspector()
            scheduleSyntaxCheck()
        }

        // An empty, never-saved tab stays off disk. Visiting this destination
        // must not commit a file to the captain's config repo.
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || snippet.persisted else {
            return
        }

        autoDetectLanguageIfNeeded(for: snippet)
        autoTitleIfNeeded(for: snippet)
        store.save(name: snippet.name, content: content)
        let wasPersisted = snippet.persisted
        snippet.persisted = true
        // A scratch tab that just earned a file joins the order for the first
        // time (and auto-detection above may have renamed it). Guarded on the
        // transition so ordinary typing does not re-write the sidecar on
        // every keystroke - `saveOrder` would no-op anyway, but not reading
        // the file at all is cheaper still.
        if !wasPersisted { persistTabOrder() }
        refreshStatusBar()
        refreshRunControls()
        onDrillSubtitleChanged?()
    }

    /// Names a pasted snippet's language, if it is still unnamed.
    ///
    /// Only fires while the snippet is genuinely undecided: still plain text,
    /// and never renamed or picked by hand. Once detection succeeds the file
    /// gains a real extension, so `language` stops being plain text and this
    /// stops firing on its own - there is no "already detected" flag to keep
    /// in step, and pasting more into a snippet cannot make its language
    /// flip-flop under the captain.
    private func autoDetectLanguageIfNeeded(for snippet: OpenSnippet) {
        guard !snippet.languageOverridden, snippet.language.id == CodePreviewLanguage.plainText.id else { return }
        guard let detected = CodePreviewLanguageDetector.detect(snippet.content) else { return }
        guard detected.id != snippet.language.id else { return }
        apply(language: detected, to: snippet, overridden: false)
    }

    /// Names a pasted snippet from its own first line, if it is still unnamed -
    /// review #3's UX11.
    ///
    /// The same three-part guard `autoDetectLanguageIfNeeded` above uses, and
    /// for the same reason: this must never overwrite a name the captain
    /// chose, and it must not be able to fire twice and make a snippet's name
    /// flip-flop as they keep typing.
    ///
    ///   - `languageOverridden` also covers a hand rename (`renameTab` sets
    ///     it), so a deliberately named tab is out of scope immediately;
    ///   - `isUntitled` is the positive test - only a `snippet-N` stem is
    ///     eligible, and the derived stem can never itself look like one;
    ///   - once it has fired, the stem is no longer `snippet-N`, so it cannot
    ///     fire again. There is no "already titled" flag to keep in step.
    ///
    /// Runs **after** language detection, deliberately: detection renames the
    /// extension, and doing it the other way round would rename the file
    /// twice for one paste.
    private func autoTitleIfNeeded(for snippet: OpenSnippet) {
        guard !snippet.languageOverridden, CodePreviewAutoTitle.isUntitled(snippet.name) else { return }
        guard let stem = CodePreviewAutoTitle.stem(fromFirstLineOf: snippet.content) else { return }
        let ext = (snippet.name as NSString).pathExtension
        let target = ext.isEmpty ? stem : "\(stem).\(ext)"
        guard target != snippet.name else { return }
        let landed = snippet.persisted
            ? store.rename(from: snippet.name, to: target)
            : uniqueName(target, excluding: snippet.key)
        setName(landed, for: snippet)
        // The order sidecar holds names, so a rename has to update it or the
        // tab jumps to wherever its new name sorts on the next launch - §6.6a.
        persistTabOrder()
        refreshStatusBar()
    }

    /// Moves a snippet onto `language` - which, because the extension is the
    /// language, means renaming its file. `overridden` records whether the
    /// captain asked for this or the detector guessed.
    private func apply(language: CodePreviewLanguage, to snippet: OpenSnippet, overridden: Bool) {
        let target = CodePreviewLanguage.filename(snippet.name, as: language)
        if target != snippet.name {
            let landed = snippet.persisted
                ? store.rename(from: snippet.name, to: target)
                : uniqueName(target, excluding: snippet.key)
            setName(landed, for: snippet)
            // Picking a language renames the file (the extension *is* the
            // language here), so the order sidecar has to follow or the tab
            // moves on the next launch - the exact thing §6.6a is about.
            persistTabOrder()
        }
        if overridden { snippet.languageOverridden = true }
        webView.call("setLanguage", payload: ["id": snippet.key, "language": language.id])
        rebuildLanguagePicker()
        refreshStatusBar()
        // A language change is a change of interpreter and formatter, so
        // both buttons have to be re-derived.
        refreshRunControls()
    }

    // MARK: Actions

    /// Open (or reveal) one saved snippet by name - ⌘K's landing action
    /// (audit §6.6b).
    ///
    /// A snippet's filename *is* its identity here (see `CodePreviewStore`'s
    /// header), so the name is the whole key. An already-open tab is selected
    /// rather than duplicated; anything else is loaded from the store into a
    /// new tab. A name the store no longer holds does nothing rather than
    /// opening an empty tab under a dead name.
    func openSnippet(named name: String) {
        if let existing = open.first(where: { $0.name == name }) {
            select(key: existing.key)
            return
        }
        guard let snippet = store.list().first(where: { $0.id == name }) else { return }
        _ = addTab(name: snippet.id, content: snippet.content, persisted: true, select: true)
    }

    /// UX4: the File menu's contextual ⌘N on this page, and `⌘K`'s "New Code
    /// Snippet" verb - the page's own toolbar action, not a second copy.
    func newSnippetFromMenu() { newSnippetTapped() }

    /// UX11's drag-and-drop file open: "the page has no […] drop-a-file-to-
    /// open".
    ///
    /// Each file becomes a tab named after the file, carrying the file's own
    /// extension - so the language is right for free (the extension *is* the
    /// language here, see `CodePreviewStore`'s header) and the auto-title above
    /// never fires on it, because the name is not a `snippet-N` placeholder.
    ///
    /// **Bounded, and it says so when it refuses.** A dropped file is
    /// arbitrary - a 2GB core dump, a JPEG, something unreadable - and this
    /// page keeps every open snippet's text in memory and writes it to a
    /// git-synced repo. So a file is read only when it is within
    /// `maximumDroppedFileBytes` and decodes as UTF-8 text, and a refusal is
    /// stated rather than silent (GL-14's spirit: a file that did not open and
    /// a file that opened empty are different things, and must read
    /// differently).
    private func openDroppedFiles(_ urls: [URL]) {
        var opened = 0
        var refused: [String] = []
        for url in urls {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= Self.maximumDroppedFileBytes else {
                refused.append("\(url.lastPathComponent) is too large to open here")
                continue
            }
            guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
                refused.append("\(url.lastPathComponent) is not a text file")
                continue
            }
            // "" excludes nothing, which is right: this is a brand new tab,
            // so every already-open name is genuinely taken.
            let name = uniqueName(CodePreviewStore.sanitize(url.lastPathComponent), excluding: "")
            let snippet = addTab(name: name, content: text, persisted: false, select: true)
            // Dropped, not pasted: the captain named this by choosing a file,
            // so neither the auto-title nor the language detector should ever
            // second-guess it.
            snippet.languageOverridden = true
            snippetChanged(key: snippet.key, content: text)
            opened += 1
        }
        if !refused.isEmpty {
            Toast.show(in: view, message: refused.joined(separator: " \u{00B7} "), kind: .warning)
        } else if opened > 0 {
            onDrillSubtitleChanged?()
        }
    }

    /// The largest file this page will read from a drop.
    ///
    /// 2 MB: comfortably past any source file a person reads, and far short of
    /// the log and dump sizes that would otherwise land in memory, in Monaco
    /// and in the captain's synced config repo. The Log Analyzer is where a
    /// large file belongs.
    static let maximumDroppedFileBytes = 2 * 1024 * 1024

    @objc private func newSnippetTapped() {
        addTab(name: nextUntitledName(), content: "", persisted: false, select: true)
        onDrillSubtitleChanged?()
        webView.call("focusEditor")
    }

    /// ⌘F. The Edit menu's "Find…" item is `nil`-target and routes through the
    /// responder chain, so this method's *name* is what makes the shortcut
    /// work here - `ConsoleController` and `ToolsController` share selector
    /// names for exactly this reason (see AGENTS.md's note on that holdover).
    @objc func showFind() {
        webView.call("find")
    }

    /// Both zoom actions go straight through `FontSizeManager`, which clamps
    /// to its own `minSize...maxSize`, persists to `AppSettings.fontSize` and
    /// notifies every observer - including this page's own, which is what
    /// actually pushes the new size into Monaco. Nothing here tracks a size of
    /// its own.
    @objc private func zoomInTapped() { FontSizeManager.shared.step(by: 1) }
    @objc private func zoomOutTapped() { FontSizeManager.shared.step(by: -1) }

    @objc private func toggleWrapTapped() {
        wrapOn.toggle()
        wrapButton.tint = wrapOn ? .accent : nil
        webView.call("setWordWrap", payload: ["on": wrapOn])
        refreshInspector()
    }

    /// FA-UX-08: the snippet's file selected in Finder, or its folder when
    /// it has no file yet. The folder is shown in Finder rather than opened:
    /// the captain picks it, and opening a folder that is an app bundle
    /// launches the app (R2-SEC-11).
    private func showInFinder() {
        if let snippet = currentSnippet, snippet.persisted {
            NSWorkspace.shared.activateFileViewerSelecting([store.root.appendingPathComponent(snippet.name)])
        } else {
            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: store.root.path)
        }
    }

    @objc private func copyTapped() {
        guard let snippet = currentSnippet, !snippet.content.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(snippet.content, forType: .string)
        Toast.show(in: view, message: "Copied \(snippet.name)")
    }

    @objc private func clearTapped() {
        guard let snippet = currentSnippet else { return }
        guard !snippet.content.isEmpty else { return }

        // G3: themed; Return still clears, as it did here.
        guard HelmConfirm.confirm(
            title: "Clear \(snippet.name)?",
            body: "This empties the snippet but keeps the tab. \u{2318}Z in the editor can undo it.",
            confirmTitle: "Clear",
            destructive: true,
            symbol: "eraser.fill",
            hue: .rose) else { return }

        snippet.content = ""
        webView.call("openSnippet", payload: [
            "id": snippet.key, "language": snippet.language.id, "content": "", "select": true,
        ])
        if snippet.persisted { store.save(name: snippet.name, content: "") }
        refreshStatusBar()
        refreshRunControls()
    }

    // MARK: Run and format (F11)

    /// ⌘R, and the toolbar's Run button.
    ///
    /// One run at a time, on purpose: a second Run while one is in flight
    /// would give the pane two writers and the captain no way to tell whose
    /// output they are reading.
    @objc func runCodeSnippet() { runTapped() }

    @objc private func runTapped() {
        guard activeRun == nil else { return }
        guard let snippet = currentSnippet else { return }
        let content = snippet.content
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            Toast.show(in: view, message: "There is nothing in this snippet to run", kind: .warning)
            return
        }
        let languageID = snippet.language.id
        guard let presence = runner.runner(for: languageID) else {
            // Not a toast: this is a state the pane exists to explain, and it
            // names the interpreters it looked for so the captain knows what
            // to install. A toast would fade before they read it.
            show(state: .finished(CodeRunOutcome(
                kind: .launchFailed, status: -1,
                output: CodeRunner.noRunnerMessage(for: languageID),
                duration: 0, sandboxPath: "", truncated: false, toolDescription: "")),
                 for: snippet.key)
            return
        }

        let key = snippet.key
        show(state: .running(tool: presence.version.map { "\(presence.tool.displayName) \($0)" }
                                ?? presence.tool.displayName),
             for: key)
        refreshRunControls()
        activeRun = runner.run(content: content, languageID: languageID) { [weak self] outcome in
            guard let self else { return }
            self.activeRun = nil
            self.show(state: .finished(outcome), for: key)
            self.refreshRunControls()
            AppLog.lifecycle.info("""
                code preview: ran a \(languageID, privacy: .public) snippet - \
                \(String(describing: outcome.kind), privacy: .public) in \
                \(outcome.duration, privacy: .public)s
                """)
        }
        // `run` answers immediately when it refuses, in which case the handle
        // is nil and the completion above has already put the reason in the
        // pane - so there is nothing to correct here, only the controls.
        refreshRunControls()
    }

    private func stopRun() {
        activeRun?.cancel()
    }

    private func copyOutput() {
        let text = workbench == nil ? outputPane.outputText : dock.visibleText
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        Toast.show(in: view, message: "Copied the output")
    }

    private func clearOutput() {
        guard let key = currentKey else { return }
        show(state: .idle, for: key)
    }

    /// The toolbar's Format button.
    ///
    /// The formatted text replaces the snippet's content wholesale, which
    /// Monaco's own `setValue` does - and `setValue` **resets Monaco's undo
    /// stack**, so ⌘Z in the editor cannot take a format back. Rather than
    /// leave the captain with an irreversible transformation of their own
    /// code, the app supplies the undo itself: the pre-format text is right
    /// here in memory, which is exactly the condition GL-33 sets for offering
    /// an Undo at all.
    @objc private func formatTapped() {
        guard !isFormatting else { return }
        guard let snippet = currentSnippet else { return }
        let before = snippet.content
        guard !before.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            Toast.show(in: view, message: "There is nothing in this snippet to format", kind: .warning)
            return
        }
        let languageID = snippet.language.id
        guard runner.formatter(for: languageID) != nil else {
            Toast.show(in: view, message: CodeRunner.noFormatterMessage(for: languageID), kind: .warning)
            return
        }

        isFormatting = true
        refreshRunControls()
        let key = snippet.key
        runner.format(content: before, languageID: languageID) { [weak self] result in
            guard let self else { return }
            self.isFormatting = false
            self.refreshRunControls()
            // The snippet may have been closed, or a different one selected,
            // while the formatter was thinking. Applying the result to
            // whatever happens to be showing now would overwrite the wrong
            // file, so it is dropped instead.
            guard let target = self.snippet(for: key) else { return }
            switch result {
            case .failure(let failure):
                // The formatter's own complaint is the useful half - a syntax
                // error's line and column - so it goes in the pane rather than
                // a toast that truncates it.
                self.show(state: .finished(CodeRunOutcome(
                    kind: .failed, status: 1, standardOutput: "", standardError: failure.combined,
                    duration: 0, sandboxPath: "", truncated: false,
                    toolDescription: "")), for: key)
            case .success(let formatted):
                guard formatted != target.content else {
                    Toast.show(in: self.view, message: "Already formatted")
                    return
                }
                self.replaceContent(of: target, with: formatted)
                Toast.showUndo(in: self.view, message: "Formatted \(target.name)") { [weak self] in
                    guard let self, let restored = self.snippet(for: key) else { return }
                    self.replaceContent(of: restored, with: before)
                }
            }
        }
    }

    /// Puts `content` into a snippet, in the editor and on disk.
    ///
    /// `openSnippet` is how the page is told about a wholesale replacement -
    /// the same call `clearTapped` uses, and the only one the vendored bundle
    /// exposes for it (adding a `replaceContent` bridge command would mean
    /// regenerating the 3.8MB Monaco bundle, which needs node and network; see
    /// `Vendor/Monaco/README.md`). `snippetChanged` is then called by hand
    /// because a native-side replacement produces no page-side change event.
    private func replaceContent(of snippet: OpenSnippet, with content: String) {
        snippet.content = content
        webView.call("openSnippet", payload: [
            "id": snippet.key, "language": snippet.language.id,
            "content": content, "select": snippet.key == currentKey,
        ])
        snippetChanged(key: snippet.key, content: content)
    }

    /// The mockup's "Runners found" list, as a popover.
    ///
    /// One row per runnable language with its interpreter and version, then
    /// the formatter for the language on screen. Absent tools are **listed as
    /// absent** rather than left out - the mockup's own `ruby · absent` row,
    /// and GL-14's rule: "this app cannot run Python" and "Python is not
    /// installed here" are different sentences.
    @objc private func runnersTapped() {
        if let existing = runnersPopover, existing.isShown {
            existing.performClose(nil)
            return
        }
        let language = currentSnippet?.language ?? CodePreviewLanguage.plainText
        // Both reads are cache-only (GL-12), and the button is disabled until
        // the warm-up has landed, so this cannot show an empty list.
        let content = CodeRunnersPopoverView(
            runners: CodeToolInventory.shared.runnerInventory(),
            currentLanguage: language,
            formatter: runner.formatter(for: language.id),
            theme: theme)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSViewController()
        popover.contentViewController?.view = content
        content.layoutSubtreeIfNeeded()
        popover.contentSize = content.fittingSize
        runnersPopover = popover
        let anchor: NSView = workbench == nil ? runnersButton : editorMoreMenu.button
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
    }

    /// Records a pane state against a snippet and shows it if that snippet is
    /// the one on screen.
    private func show(state: CodeRunPaneState, for key: String) {
        if case .idle = state {
            paneStates.removeValue(forKey: key)
        } else {
            paneStates[key] = state
        }
        guard key == currentKey else { return }
        renderPane()
    }

    /// Draws whatever the selected tab's last run was - or hides the pane.
    private func renderPane() {
        let state = currentKey.flatMap { paneStates[$0] } ?? .idle
        if let workbench {
            dock.render(state)
            if case .idle = state { workbench.setDockVisible(false) } else { workbench.setDockVisible(true) }
            refreshRunStatus()
            return
        }
        outputPane.render(state)
        let showing: Bool
        if case .idle = state { showing = false } else { showing = true }
        outputPaneHeight?.constant = showing ? CodeRunOutputPane.preferredHeight : 0
        // Deactivate before activating: two active `statusBar.top ==` ties are
        // a required conflict, and AppKit resolves those by breaking one and
        // quietly resizing something - see gotcha (13).
        if showing {
            statusBarBelowEditor?.isActive = false
            statusBarBelowPane?.isActive = true
        } else {
            statusBarBelowPane?.isActive = false
            statusBarBelowEditor?.isActive = true
        }
        // A tie does not re-derive itself on every change (gotcha (14)), and
        // this one changes the editor's own height - so the pass is forced
        // rather than hoped for.
        view.layoutSubtreeIfNeeded()
    }

    /// Enables Run and Format for what the current snippet can actually do.
    ///
    /// A disabled button with a tooltip that says why beats a button that
    /// fails - which is the whole of F11's "handle the case where the
    /// interpreter isn't installed".
    private func refreshRunControls() {
        let language = currentSnippet?.language ?? CodePreviewLanguage.plainText
        let hasContent = !(currentSnippet?.content.trimmingCharacters(in: .whitespacesAndNewlines)
                            .isEmpty ?? true)
        let runnerPresence = runner.runner(for: language.id)
        let formatterPresence = runner.formatter(for: language.id)
        // "Not probed yet" is a third state, and GL-14's rule applies to it:
        // it is not "not installed". Both buttons stay off and say so until
        // the warm-up lands, which is a fraction of a second after the page
        // first appears.
        let known = runner.isWarm
        defer {
            refreshRunStatus()
            refreshInspector()
        }

        runButton.isEnabled = known && runnerPresence != nil && hasContent
            && activeRun == nil && CodeSandbox.isAvailable
        // FA-UX-08: in the sidebar layout Run, its status and the sandbox
        // chip appear only for a language this page can run, rather than
        // standing there disabled saying "Plain Text does not run".
        if workbench != nil {
            let runs = CodeRunCatalog.runRecipe(for: language.id) != nil
            for control in [runButton, runStatus, sandboxChip] as [NSView] { control.isHidden = !runs }
        }
        formatButton.isEnabled = known && formatterPresence != nil && hasContent && !isFormatting
        runnersButton.isEnabled = known

        if !known {
            let waiting = "Checking which interpreters and formatters this machine has\u{2026}"
            runButton.toolTip = waiting
            formatButton.toolTip = waiting
            runnersButton.toolTip = waiting
            return
        }
        runnersButton.toolTip = "Which runners and formatters this machine has"

        if !CodeSandbox.isAvailable {
            runButton.toolTip = CodeRunner.sandboxMissingMessage
        } else if let runnerPresence {
            let tool = runnerPresence.version.map { "\(runnerPresence.tool.displayName) \($0)" }
                ?? runnerPresence.tool.displayName
            runButton.toolTip = "Run this snippet with \(tool), sandboxed to a temp directory "
                + "with no network and a \(Int(CodeRunner.wallClock))s limit (\u{2318}R)"
        } else {
            runButton.toolTip = CodeRunner.noRunnerMessage(for: language.id)
        }
        formatButton.toolTip = formatterPresence
            .map { "Format this snippet with \($0.tool.displayName)" }
            ?? CodeRunner.noFormatterMessage(for: language.id)
    }

    @objc private func languagePicked() {
        guard let snippet = currentSnippet else { return }
        let index = languagePicker.indexOfSelectedItem
        guard index >= 0, index < CodePreviewLanguage.all.count else { return }
        let language = CodePreviewLanguage.all[index]
        // Marked overridden **before** the no-op check, not after. Picking the
        // language a snippet is already on is not a no-op: it is the captain
        // saying "yes, really" - and the one case where that matters is
        // choosing Plain Text on a snippet that is already plain text, which
        // is exactly when detection would otherwise re-fire on the next paste
        // and overrule them.
        snippet.languageOverridden = true
        guard language.id != snippet.language.id else { return }
        apply(language: language, to: snippet, overridden: true)
        onDrillSubtitleChanged?()
    }

    // MARK: Rendering

    private func rebuildLanguagePicker() {
        let titles = CodePreviewLanguage.all.map(\.displayName)
        if languagePicker.itemTitles != titles {
            languagePicker.removeAllItems()
            languagePicker.addItems(withTitles: titles)
        }
        let current = currentSnippet?.language ?? CodePreviewLanguage.plainText
        if let index = CodePreviewLanguage.all.firstIndex(where: { $0.id == current.id }) {
            languagePicker.selectItem(at: index)
        }
    }

    private func refreshStatusBar() {
        let language = currentSnippet?.language ?? CodePreviewLanguage.plainText
        if cursor.selected > 0 {
            cursorLabel.stringValue = "Ln \(cursor.line), Col \(cursor.column)  (\(cursor.selected) selected)"
        } else {
            cursorLabel.stringValue = "Ln \(cursor.line), Col \(cursor.column)"
        }
        languageLabel.stringValue = language.displayName
        syncLabel.stringValue = syncLook?.text ?? "Checking\u{2026}"
        indentLabel.stringValue = Self.indentationText(cursor)
        indentLabel.isHidden = workbench == nil || indentLabel.stringValue.isEmpty || open.isEmpty
        styleStatusLabels()
    }

    /// "Spaces: 2" or "Tab size: 4", as VS Code's status bar says it, from
    /// the model's own options. Empty until the page has reported them.
    static func indentationText(_ cursor: CodePreviewCursor) -> String {
        guard cursor.tabSize > 0 else { return "" }
        return cursor.insertSpaces ? "Spaces: \(cursor.tabSize)" : "Tab size: \(cursor.tabSize)"
    }

    private func report(error: String) {
        lastError = error
        AppLog.lifecycle.error("code preview page error: \(error, privacy: .public)")
        onDrillSubtitleChanged?()
    }

    // MARK: Overlay

    private func showOverlay(symbol: String, title: String, body: String) {
        overlayState?.removeFromSuperview()
        let state = HelmEmptyState(symbol: symbol, title: title, body: body,
                                   size: .standard, boxed: false,
                                   hue: RailDestination.codePreview.domainHue,
                                   artwork: RailDestination.codePreview.drillHeaderArtwork)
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
        // **`ThemeManager.swift`'s checklist item 2 - the root cause of the
        // captain's "Code Preview only half re-themes" report**, and the same
        // one-line omission `StickyBoardController` had. Without it, every
        // system-semantic colour in this subtree resolves against the OS's own
        // light/dark rather than the active Helm theme: the language popup's
        // menu, the find widget's field editor, focus rings, and - most
        // visibly on this page - the scroller chrome. The layer-backed fills
        // below always tracked the theme, which is why the page looked
        // half-right rather than plainly wrong. Every other destination in the
        // app has done this for years.
        view.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)

        view.layer?.backgroundColor = HelmTheme.nsColor(theme.backgroundHex).cgColor
        toolbar.applyTheme(theme)
        if let workbench {
            // Inside the sidebar layout's editor card the code is a flat well
            // on Monaco's own ground, not a second card.
            editorCard.layer?.cornerRadius = 0
            editorCard.layer?.borderWidth = 0
            editorCard.layer?.backgroundColor = HelmTheme.nsColor(theme.backgroundHex).cgColor
            workbench.applyTheme(theme)
            refreshRunStatus()
            refreshSyncFooter()
        } else {
            HelmCard.applyCardSurface(to: editorCard, theme: theme,
                                      cornerRadius: HelmMetrics.rCard,
                                      daylightRadius: HelmMetrics.dSurface)
        }
        statusBar.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        statusSeparator.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
        // Opaque, unlike a page's own empty-state container: this one sits
        // *over* a live web view rather than beside it, so it has to hide what
        // is behind it.
        overlay.wantsLayer = true
        overlay.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        startState.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        startState.applyTheme(theme)
        overlayState?.applyTheme(theme)
        loadingState?.applyTheme(theme)
        outputPane.applyTheme(theme)
        sidebar.applyTheme(theme)
        resizeHandle.lineColor = HelmTheme.nsColor(theme.chromeLineHex)
        styleChips()
        styleStatusLabels()
        pushTheme()
    }

    private func styleStatusLabels() {
        let muted = HelmTheme.mutedInk(theme)
        for label in [cursorLabel, languageLabel, encodingLabel, syncLabel, indentLabel] {
            label.font = HelmType.caption()
            label.textColor = muted
        }
        // A sync failure is the one thing in this bar the captain has to act
        // on, so it is the one thing allowed to shout.
        if case .failed = syncStatus {
            syncLabel.textColor = HelmContrast.legibleTintedText(
                tintHex: HelmTint.critical.hex(in: theme),
                over: HelmTheme.nsColor(theme.chromeBackgroundHex),
                theme: theme)
        }
    }

    /// Monaco has its own theme concept, and it follows this app's rather than
    /// the OS's - the whole point of the destination is that pasted code reads
    /// as part of the app. See `CodePreviewTheme` for where the colours come
    /// from and why they are the theme's own ANSI set.
    ///
    /// GL-11: log before degrading. A JS-side `setTheme` failure (the
    /// `Key.operatorToken` wire-name mismatch this exact call site once hit,
    /// see `CodePreviewTheme.Key`'s own doc comment) replies `{ok: false}`
    /// rather than crashing the page, so a fire-and-forget call here would
    /// leave Monaco silently stuck on whatever theme it last had - which is
    /// precisely what shipped undetected before. This is not fatal (the
    /// editor stays usable, just visually out of sync with the app), so it is
    /// logged rather than surfaced as an error banner.
    private func pushTheme() {
        guard webView.isReady else { return }
        pushPresentation()
        webView.call("setTheme", payload: ["theme": CodePreviewTheme.palette(for: theme)]) { result in
            if case .failure(let error) = result {
                AppLog.lifecycle.error("code preview: theme push failed: \(error.message, privacy: .public)")
            }
        }
    }

    private func pushFontSize(_ size: CGFloat) {
        guard webView.isReady else { return }
        webView.call("setFontSize", payload: ["size": Double(size)])
    }

    // MARK: The sidebar layout

    /// Moves the page from the floating bar's arrangement into the
    /// Workbench one. Called once; the page never moves back.
    ///
    /// Every view keeps its controller-owned state and wiring: the snippet
    /// list, the tab strip, the editor surface and the status bar are the
    /// same objects, re-placed. Removing each one from the root first drops
    /// every constraint the root held for it, so nothing of the old geometry
    /// can fight the new one.
    private func buildWorkbench() {
        let root = view
        for view in [toolbar, editorCard, outputPane, statusBar, sidebar, resizeHandle] as [NSView] {
            view.removeFromSuperview()
        }
        // Out of the page toolbar: the tab strip goes to the editor card and
        // the list toggle to the toolbar card. The tab scroller's leading
        // edge was tied to the toggle, so it is re-tied to the strip.
        tabStrip.removeFromSuperview()
        sidebarButton.removeFromSuperview()
        tabScroll.leadingAnchor.constraint(equalTo: tabStrip.leadingAnchor).isActive = true
        for view in pageActionViews { view.removeFromSuperview() }
        // The floating bar's column width is a constraint on the list view
        // itself, so it survives the move and would tie with the card's own
        // width at the same priority - measured as a 220pt column where the
        // narrow layout asks for 200.
        sidebarWidth.isActive = false

        runButton.variant = .primary
        runButton.size = .regular
        runButton.title = "Run script"
        runButton.setAccessibilityLabel("Run script")
        sidebar.usesCardHeader = true
        for snippet in open { snippet.chip.useFileNameTruncation(maximumWidth: Self.fileTabMaximumWidth) }
        undoButton.isEnabled = false
        redoButton.isEnabled = false
        undoButton.setAccessibilityLabel("Undo")
        redoButton.setAccessibilityLabel("Redo")
        expandButton.setAccessibilityLabel("Expand the editor")
        languagePicker.setAccessibilityLabel("Language")

        // The status bar: position, language, encoding and indentation lead;
        // the sync state trails - the concept's arrangement.
        for label in [languageLabel, encodingLabel] {
            statusTrailing.removeArrangedSubview(label)
            label.removeFromSuperview()
            statusLeading.addArrangedSubview(label)
        }
        statusLeading.addArrangedSubview(indentLabel)
        statusLeading.spacing = HelmMetrics.s4

        let slot = { CodePreviewToolbarSeparatorSlot() }
        let (afterLanguage, beforeSize) = (slot(), slot())
        let parts = CodePreviewWorkbenchView.Parts(
            snippetList: sidebar,
            syncFooter: syncFooter,
            quickActions: [newSnippetAction, importAction],
            toolbarLeading: [sidebarButton, slot(), languagePicker, afterLanguage, formatButton, undoButton, redoButton,
                             beforeSize, zoomStepper],
            runStatus: runStatus,
            runButton: runButton,
            trailingChip: sandboxChip,
            // FA-UI-05: what gives way first in a narrow window.
            toolbarOverflow: [[beforeSize, zoomStepper], [formatButton], [afterLanguage, undoButton, redoButton]],
            toolbarCompact: { [weak self] compact in self?.setToolbarCompact(compact) },
            tabStrip: tabStrip,
            titleRow: titleRow,
            codeArea: editorCard,
            dock: dock,
            // UX-21: the facts are the inspector's (`factsView`), so the
            // editor takes the width.
            inspectorCards: [],
            statusBar: statusBar)
        for card in [runConfigurationCard, scriptChecksCard, editorPreferencesCard] {
            factsView.addArrangedSubview(card)
            card.widthAnchor.constraint(equalTo: factsView.widthAnchor, constant: -2 * HelmMetrics.s3).isActive = true
        }
        let workbench = CodePreviewWorkbenchView(parts: parts)
        root.addSubview(workbench)
        NSLayoutConstraint.activate([
            workbench.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            workbench.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            workbench.topAnchor.constraint(equalTo: root.topAnchor),
            workbench.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        self.workbench = workbench

        dock.onStop = { [weak self] in self?.stopRun() }
        dock.onCopy = { [weak self] in self?.copyOutput() }
        dock.onClear = { [weak self] in self?.clearOutput() }

        applySidebarVisibility()
        applyTheme()
        refreshStartState()
        refreshStatusBar()
        refreshTitleRow()
        renderPane()
        refreshRunControls()
        refreshSyncFooter()
        refreshInspector()
        refreshEditorInfo()
        pushPresentation()
        scheduleSyntaxCheck()
        view.layoutSubtreeIfNeeded()
        revealActiveSnippet()
    }

    /// The editor surface's sidebar-layout look: room above the first line
    /// and the current-line bar in the theme's accent.
    private func pushPresentation() {
        guard workbench != nil, webView.isReady else { return }
        webView.call("setPresentation", payload: [
            "paddingTop": Double(CodePreviewWorkbenchMetrics.codeTopPadding),
            // CSS wants the `#`; a theme's hex is stored without one.
            "currentLineBar": theme.accentHex.hasPrefix("#") ? theme.accentHex : "#" + theme.accentHex,
        ])
    }

    private func refreshTitleRow() {
        guard workbench != nil else { return }
        // FA-UX-08: the folder is the More menu's "Show in Finder", not a
        // second line of text on every snippet.
        titleRow.set(name: currentSnippet?.name ?? "", folder: "")
    }

    /// Where a snippet lives, short enough for the title row: the last two
    /// folders ("…/GrandLineDocs/code-snippets/"), or the whole tilde path
    /// when that is already short. The full path is the label's tooltip.
    static func folderDisplay(_ path: String) -> String {
        let tilde = (path as NSString).abbreviatingWithTildeInPath
        let parts = tilde.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count > 3 else { return tilde.hasSuffix("/") ? tilde : tilde + "/" }
        return "\u{2026}/" + parts.suffix(2).joined(separator: "/") + "/"
    }

    private func refreshRunStatus() {
        guard workbench != nil else { return }
        let language = currentSnippet?.language ?? CodePreviewLanguage.plainText
        let state = currentKey.flatMap { paneStates[$0] } ?? .idle
        let hasContent = !(currentSnippet?.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        runStatus.set(CodePreviewWorkbenchStatus.line(
            pane: state, runnerKnown: runner.isWarm, hasRunner: runner.runner(for: language.id) != nil,
            runnable: CodeRunCatalog.runRecipe(for: language.id) != nil, hasContent: hasContent,
            sandboxAvailable: CodeSandbox.isAvailable, languageName: language.displayName), theme: theme)
    }

    private func refreshSyncFooter() {
        guard workbench != nil else { return }
        syncFooter.set(look: syncLook, theme: theme)
    }

    private var inspectorInput: CodePreviewInspectorModel.Input {
        let language = currentSnippet?.language ?? CodePreviewLanguage.plainText
        let content = currentSnippet?.content ?? ""
        var syntax: CodeSyntaxCheck?
        if let result = syntaxResult, result.key == currentKey, result.content == content,
           result.language == language.id {
            syntax = result.check
        }
        return CodePreviewInspectorModel.Input(
            language: language, content: content, runnerKnown: runner.isWarm,
            runner: runner.runner(for: language.id), sandboxAvailable: CodeSandbox.isAvailable,
            syntax: syntax, lineNumbers: editorLineNumbers, wordWrap: wrapOn,
            fontFamily: editorFontFamily, fontSize: FontSizeManager.shared.size)
    }

    private func refreshInspector() {
        guard workbench != nil else { return }
        let input = inspectorInput
        applySandboxChipWords(sandboxAvailable: input.sandboxAvailable)
        sandboxChip.labelColorOverride = HelmContrast.legibleOn(
            fill: HelmTheme.nsColor(theme.chromeBackgroundHex),
            preferring: HelmTheme.nsColor((input.sandboxAvailable ? HelmTint.good : HelmTint.critical).hex(in: theme)))
        runConfigurationCard.setRows(CodePreviewInspectorModel.runConfiguration(input),
                                     note: CodePreviewInspectorModel.safetyNote(sandboxAvailable: input.sandboxAvailable))
        scriptChecksCard.setChecks(CodePreviewInspectorModel.checks(input))
        editorPreferencesCard.setRows(CodePreviewInspectorModel.editorPreferences(input))
    }

    /// Asks Monaco what it is really drawing with.
    private func refreshEditorInfo() {
        guard workbench != nil, webView.isReady else { return }
        webView.call("editorInfo") { [weak self] result in
            guard let self, case .success(let body) = result else { return }
            self.editorFontFamily = body["fontFamily"] as? String
            self.editorLineNumbers = body["lineNumbers"] as? Bool
            // The indentation is per model, so a tab switch re-reads it here
            // rather than waiting for the caret to move.
            if let tabSize = body["tabSize"] as? Int {
                self.cursor.tabSize = tabSize
                self.cursor.insertSpaces = (body["insertSpaces"] as? Bool) ?? true
                self.refreshStatusBar()
            }
            self.refreshInspector()
        }
    }

    /// The Script checks card's parse-only check, for the snippet on screen.
    /// Runs when the text, the language or the tab changes - the page's own
    /// 500ms debounce already spaces edits out - and only in the sidebar
    /// layout, which is the only place the result is shown.
    private func scheduleSyntaxCheck() {
        guard workbench != nil, runner.isWarm, let snippet = currentSnippet else { return }
        let key = snippet.key
        let content = snippet.content
        let language = snippet.language.id
        if let result = syntaxResult, result.key == key, result.content == content, result.language == language { return }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              runner.runner(for: language) != nil else { return }
        syntaxGeneration += 1
        let generation = syntaxGeneration
        refreshInspector()
        runner.checkSyntax(content: content, languageID: language) { [weak self] check in
            guard let self, generation == self.syntaxGeneration else { return }
            self.syntaxResult = (key, content, language, check)
            self.refreshInspector()
        }
    }

    private func editPending(key: String) {
        guard workbench != nil, let snippet = snippet(for: key), !snippet.hasPendingEdit else { return }
        snippet.hasPendingEdit = true
        snippet.chip.showsUnsavedMarker = true
        refreshSidebar()
    }

    private func clearPendingEdit(_ snippet: OpenSnippet) {
        guard snippet.hasPendingEdit else { return }
        snippet.hasPendingEdit = false
        snippet.chip.showsUnsavedMarker = false
        refreshSidebar()
    }

    @objc private func undoTapped() { webView.call("undo") }
    @objc private func redoTapped() { webView.call("redo") }

    @objc private func toggleExpandTapped() {
        guard let workbench else { return }
        workbench.setExpanded(!workbench.isExpanded)
        expandButton.tint = workbench.isExpanded ? .accent : nil
        expandButton.toolTip = workbench.isExpanded
            ? "Restore the snippet list and the side cards"
            : "Expand the editor - hide the snippet list and the side cards"
        view.layoutSubtreeIfNeeded()
    }

    /// Quick actions' Import file: an open panel, then exactly the drop path
    /// (`openDroppedFiles`), so the size and text limits are the same ones.
    @objc private func importFileTapped() {
        guard let window = view.window else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Import"
        panel.message = "Each file opens as a new snippet. Text files up to 2 MB."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK else { return }
            self?.openDroppedFiles(panel.urls)
        }
    }

    // MARK: Probe / self-test surface

    #if FM_SELFTESTS
    var debugWorkbench: CodePreviewWorkbenchView? { workbench }
    var debugDock: CodeRunResultsDock { dock }
    var debugTitleRow: CodePreviewEditorTitleRow { titleRow }
    var debugRunStatus: CodePreviewRunStatus { runStatus }
    var debugSyncFooter: CodePreviewSyncFooter { syncFooter }
    var debugInspectorCards: [CodePreviewInspectorCard] { [runConfigurationCard, scriptChecksCard, editorPreferencesCard] }
    var debugRunButton: HelmButton { runButton }
    var debugFormatButton: HelmButton { formatButton }
    var debugUndoButton: HelmButton { undoButton }
    var debugRedoButton: HelmButton { redoButton }
    var debugExpandButton: HelmButton { expandButton }
    var debugLanguagePicker: HelmPopUpButton { languagePicker }
    var debugEditorMoreMenu: HelmOverflowMenu { editorMoreMenu }
    var debugQuickActions: [CodePreviewQuickActionButton] { [newSnippetAction, importAction] }
    var debugIndentText: String { indentLabel.isHidden ? "" : indentLabel.stringValue }
    var debugStatusLeadingTexts: [String] {
        statusLeading.arrangedSubviews.compactMap { ($0 as? NSTextField).flatMap { $0.isHidden ? nil : $0.stringValue } }
    }
    var debugStatusTrailingTexts: [String] {
        statusTrailing.arrangedSubviews.compactMap { ($0 as? NSTextField).flatMap { $0.isHidden ? nil : $0.stringValue } }
    }
    var debugPageActionViews: [NSView] { pageActionViews }
    func debugImport(_ urls: [URL]) { openDroppedFiles(urls) }
    func debugHasPendingEdit(name: String) -> Bool { open.first(where: { $0.name == name })?.hasPendingEdit ?? false }
    var debugWebView: CodePreviewWebView { webView }
    var debugOverlayVisible: Bool { !overlay.isHidden && !overlayLeaving }
    /// R4-UI-09: the no-snippet invitation, and its New snippet button.
    var debugStartStateVisible: Bool { !startState.isHidden }
    var debugNewSnippetInvitation: HelmButton { newSnippetInvitation }
    var debugPasteInvitation: HelmButton { pasteInvitation }
    var debugStarterButtons: [HelmButton] { starterButtons }
    var debugStatusBarLabelsHidden: Bool { cursorLabel.isHidden && languageLabel.isHidden && encodingLabel.isHidden }
    var debugRunControlsHidden: Bool { runButton.isHidden && runStatus.isHidden && sandboxChip.isHidden }
    var debugTabNames: [String] { open.map(\.name) }
    var debugCurrentName: String? { currentSnippet?.name }
    var debugCurrentLanguage: String? { currentSnippet?.language.id }
    var debugStatusLine: String { "\(cursorLabel.stringValue) | \(languageLabel.stringValue) | \(encodingLabel.stringValue) | \(syncLabel.stringValue)" }
    var debugEditorCard: NSView { editorCard }
    var debugZoomStepper: HelmZoomStepper { zoomStepper }
    func debugRestore() { restoreSnippetsIfNeeded() }
    func debugNewSnippet() { newSnippetTapped() }
    func debugSimulateEdit(name: String, content: String) {
        guard let snippet = open.first(where: { $0.name == name }) else { return }
        snippetChanged(key: snippet.key, content: content)
    }
    func debugPickLanguage(_ id: String) {
        guard let index = CodePreviewLanguage.all.firstIndex(where: { $0.id == id }) else { return }
        languagePicker.selectItem(at: index)
        languagePicked()
    }
    func debugCloseCurrent() {
        guard let key = currentKey else { return }
        closeTab(key: key)
    }
    func debugSelect(name: String) {
        guard let snippet = open.first(where: { $0.name == name }) else { return }
        select(key: snippet.key)
    }
    /// Drives the late-clone retry directly. The real trigger is a git status
    /// change, which a scratch-rooted store never produces (it has no git sync
    /// at all) - so a suite has to call the decision rather than wait for a
    /// signal that cannot arrive.
    func debugRetryRestoreAfterLateClone() { retryRestoreIfCloneArrivedLate() }
    var debugOutputPane: CodeRunOutputPane { outputPane }
    var debugCurrentSnippetKey: String? { currentKey }
    var debugStatusBarFrame: NSRect { statusBar.frame }
    static var debugCardInset: CGFloat { cardInset }
    var debugRunButtonEnabled: Bool { runButton.isEnabled }
    var debugFormatButtonEnabled: Bool { formatButton.isEnabled }
    var debugRunButtonTooltip: String? { runButton.toolTip }
    var debugFormatButtonTooltip: String? { formatButton.toolTip }
    var debugOutputPaneHeight: CGFloat { outputPaneHeight?.constant ?? -1 }
    var debugOutputPaneTopGap: CGFloat { outputPaneTopGap?.constant ?? -1 }
    var debugIsRunning: Bool { activeRun != nil }
    func debugRun() { runTapped() }
    func debugFormat() { formatTapped() }
    func debugStopRun() { stopRun() }
    func debugClearOutput() { clearOutput() }
    func debugRefreshRunControls() { refreshRunControls() }
    var debugRunnersPopover: NSPopover? { runnersPopover }
    func debugShowRunners() { runnersTapped() }
    /// Drives the pane through a state without running anything, so a suite
    /// can assert every rendering - including the ones that need a tool this
    /// machine may not have.
    func debugShowPane(_ state: CodeRunPaneState) {
        guard let key = currentKey else { return }
        show(state: state, for: key)
    }
    var debugSidebar: CodePreviewFileSidebar { sidebar }
    var debugResizeHandle: CodePreviewSidebarResizeHandle { resizeHandle }
    var debugSidebarButton: HelmButton { sidebarButton }
    var debugPlusButton: HelmButton { plusButton }
    var debugTabScroll: CodePreviewTabStripScrollView { tabScroll }
    var debugSidebarWidth: CGFloat { sidebarWidth.constant }
    func debugChip(named name: String) -> TabChipView? { open.first(where: { $0.name == name })?.chip }
    func debugNewSnippet(named name: String, content: String) {
        let snippet = store.create(name: name, content: content)
        addTab(name: snippet.id, content: content, persisted: true, select: true)
    }
    func debugRename(from: String, to: String) {
        guard let snippet = open.first(where: { $0.name == from }) else { return }
        renameTab(key: snippet.key, to: to)
    }
    #endif
}

// MARK: - The page's file-drop root (review #3's UX11)

/// The Code Preview page's root view, which accepts dropped files.
///
/// The same four-override recipe `LogAnalyzerController`'s own drop well uses,
/// and deliberately the same shape rather than a second one - a drop target
/// that highlighted differently on two pages of one app would read as two
/// different affordances.
///
/// It accepts **any** file and lets the controller decide: the filter that
/// matters is "is this readable text, and is it small enough", which cannot be
/// answered from an extension. Refusing by extension would also mean refusing
/// the extension-less files (`Makefile`, `Dockerfile`, a shell script) that are
/// exactly what someone drags onto a code viewer.
final class CodePreviewDropView: NSView {
    var onDropFiles: (([URL]) -> Void)?

    private var isHighlighted = false {
        didSet { needsDisplay = true }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func urls(from sender: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let objects = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options)
        return (objects as? [URL] ?? []).filter { url in
            // A directory is not something this page can open, and dropping a
            // folder of 400 files would open 400 tabs.
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            return exists && !isDirectory.boolValue
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let accepted = !urls(from: sender).isEmpty
        isHighlighted = accepted
        return accepted ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { isHighlighted = false }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isHighlighted = false
        let files = urls(from: sender)
        guard !files.isEmpty else { return false }
        onDropFiles?(files)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard isHighlighted else { return }
        let accent = HelmTheme.nsColor(ThemeManager.shared.theme.accentHex)
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2),
                                xRadius: HelmMetrics.rCard, yRadius: HelmMetrics.rCard)
        accent.withAlphaComponent(0.08).setFill()
        path.fill()
        accent.withAlphaComponent(0.8).setStroke()
        path.lineWidth = 2
        path.stroke()
    }

    #if FM_SELFTESTS
    /// So a suite can drive the real accept/refuse decision without a live
    /// drag session, which needs a window server and a mouse.
    func debugAcceptedURLs(_ urls: [URL]) -> [URL] {
        urls.filter { url in
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            return exists && !isDirectory.boolValue
        }
    }
    #endif
}

extension CodePreviewController {
    func buildSidebarPresentation() {
        buildWorkbench()
    }
}

// MARK: - UX-21: the facts in the inspector

extension CodePreviewController: WorkspaceInspectorSource {
    /// The chip's words: what the runs are, in two words, and what opens.
    static func sandboxChipWords(sandboxAvailable: Bool, compact: Bool = false) -> (title: String, toolTip: String) {
        sandboxAvailable
            ? (compact ? "Sandboxed" : "Sandboxed \u{00B7} no network",
               "Runs are sandboxed with no network. Show the run configuration, script checks and editor preferences")
            : (compact ? "Refused" : "Runs refused",
               "sandbox-exec is missing, so runs are refused. Show the run configuration and checks")
    }

    /// FA-UI-05: Run and the chip in their short words, the workbench's last
    /// stage in a window too narrow for their full ones. The full words stay
    /// in the tooltip and the VoiceOver label.
    private func setToolbarCompact(_ compact: Bool) {
        toolbarCompact = compact
        let title = compact ? "Run" : "Run script"
        if runButton.title != title { runButton.title = title }
        runButton.accessibilityLabelOverride = "Run script"
        applySandboxChipWords(sandboxAvailable: CodeSandbox.isAvailable, refit: false)
    }

    private func applySandboxChipWords(sandboxAvailable: Bool, refit: Bool = true) {
        let words = Self.sandboxChipWords(sandboxAvailable: sandboxAvailable, compact: toolbarCompact)
        let full = Self.sandboxChipWords(sandboxAvailable: sandboxAvailable).title
        let changed = sandboxChip.title != words.title
        if changed { sandboxChip.title = words.title }
        sandboxChip.toolTip = words.toolTip
        // `HelmButton.accessibilityLabel()` answers its title before
        // anything `setAccessibilityLabel` stored, so this sentence never
        // reached VoiceOver until it went through the override.
        sandboxChip.accessibilityLabelOverride = full + ". Shows the run configuration, script checks and editor preferences"
        if changed, refit { workbench?.refitToolbar() }
    }

    /// The facts once the chip asked for them, and nothing before: a page
    /// with content is a page with details to show, which the shell makes
    /// room for (measured: a 858pt window grew to 941pt on every visit).
    var inspectorContent: WorkspaceInspectorContent? {
        guard workbench != nil, factsRequested else { return nil }
        return WorkspaceInspectorContent(title: "Sandbox and checks", view: factsView)
    }

    /// The inspector closing puts the facts away until the chip is pressed
    /// again.
    func inspectorShouldClose() -> Bool {
        factsRequested = false
        return true
    }

    var inspectorEmptyText: (title: String, body: String) {
        ("Sandbox and checks", "The run configuration, script checks and editor preferences show here.")
    }

    @objc func sandboxChipTapped() {
        factsRequested = true
        refreshInspector()
        onInspectorContentChanged?()
        onShowInspector?()
    }

    #if FM_SELFTESTS
    var debugFactsView: NSStackView { factsView }
    #endif
}

// FA-UX-03: the snippets' sync, as the header's one chip shows it.
extension CodePreviewController: WorkspaceSyncStatusProviding {
    var workspaceSyncInput: SyncChipInput { store.gitSync == nil ? .notSetUp : syncStatus.chipInput }
}

/// FA-UX-08: Edit > Paste reaches the page only to start a snippet, so it is
/// offered only while none is open. Every other item this page answers keeps
/// AppKit's default, which is enabled.
extension CodePreviewController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard menuItem.action == #selector(paste(_:)) else { return true }
        return hasNoSnippetOpen
    }
}
