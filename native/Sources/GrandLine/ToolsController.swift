// Grand Line - native macOS app.
//
// "Tools" (cockpit-tools-page-core), phase 1 of 3 of a captain-reviewed
// HTML mockup for everyday DevOps utilities. Nine genuinely functional
// tools: YAML validate/beautify, JSON validate/beautify, Base64
// encode/decode, JWT decode, a Unix timestamp converter, a Mergely-style
// diff (phase 2, cockpit-tools-page-diff), and - phase 3,
// cockpit-tools-page-specialist - a certificate inspector, a cron next-run
// explainer, and a Kubernetes resource-unit converter, closing out the
// originally-scoped three-phase Tools page. Each kind-specific tool's own
// UI/logic lives in `ToolInstance.swift`, not here - see that file's
// "MARK: Certificate"/"MARK: Cron"/"MARK: Resource units" sections for the
// three phase-3 tools, plus `CertInspector.swift`/`CronExplainer.swift`/
// `ResourceUnits.swift` for their pure logic.
//
// `fm/cockpit-tools-page-multi-session` merged before phase 3 landed and
// gave this page a tab strip
// mirroring Console's ([TabModel] + TabChipView, see ConsoleController.swift)
// so a captain can hold several independent instances of a tool open at
// once - three separate Diff sessions comparing different things, each with
// its own inputs/output. `ToolsController` now only owns the tab strip, the
// landing-grid "pick a tool to open" picker, and which tab's view is
// currently shown; each tab's actual tool logic lives in its own
// `ToolInstance` (see ToolInstance.swift) - the same split Console already
// has between `ConsoleController` (tab lifecycle/chrome) and `TabModel`
// (one tab's own state).
//
// The landing grid is reused as the tool picker for New (⌘T): it's shown
// whenever there are no tabs, or after clicking the tab bar's "+" - clicking
// a card there always opens a *new* tab of that kind (never re-selects an
// existing one), matching the literal "open a new browser tab" mental model
// the captain asked for. Duplicate (⌘D) copies the current tab's kind AND
// its current input content into a new tab (`ToolInstance.snapshotContent`/
// `restoreContent`). Close (⌘W) closes one tab; closing the last tab
// returns to the picker - Tools' equivalent of Console's "never leave the
// window empty" rule, since the picker (not a blank tool) is this page's
// natural empty state.

import AppKit

enum ToolKind: String, CaseIterable {
    // Scratchpad leads the grid deliberately: it is the one tool here a
    // captain opens without a document in hand (F9 of full review #3 §8), and
    // the reviewed mockup shows it first in the strip.
    //
    // Stack Lookout closes the grid: it is the one tool here that is not a
    // self-contained utility. It shows a separate project's page from a local
    // checkout and runs that project's collector (`StackLookoutPanel`).
    case scratchpad, yaml, json, base64, jwt, timestamp, diff, cert, cron, resource, stackLookout

    var title: String {
        switch self {
        case .scratchpad: return "Scratchpad Calculator"
        case .yaml: return "YAML Validate & Beautify"
        case .json: return "JSON Validate & Beautify"
        case .base64: return "Base64 Encode/Decode"
        case .jwt: return "JWT Decoder"
        case .timestamp: return "Unix Timestamp Converter"
        case .diff: return "Diff"
        case .cert: return "Certificate Inspector"
        case .cron: return "Cron Next-Run Explainer"
        case .resource: return "Resource Unit Converter"
        case .stackLookout: return "Stack Lookout"
        }
    }

    /// The tab-chip name for the first open instance of this kind - a second
    /// concurrent instance is "\(shortName) 2", a third "\(shortName) 3", etc.
    /// (`ToolsController.defaultName(for:)`).
    var shortName: String {
        switch self {
        case .scratchpad: return "Scratchpad"
        case .yaml: return "YAML"
        case .json: return "JSON"
        case .base64: return "Base64"
        case .jwt: return "JWT"
        case .timestamp: return "Timestamp"
        case .diff: return "Diff"
        case .cert: return "Cert"
        case .cron: return "Cron"
        case .resource: return "Resource"
        case .stackLookout: return "Lookout"
        }
    }

    var description: String {
        switch self {
        case .scratchpad: return "A live pad: type a line, see its answer. Maths, units, currencies, dates, hex, and variables."
        case .yaml: return "Check a YAML document (or multi-resource manifest) for errors, or reformat it."
        case .json: return "Check a JSON document for errors, or reformat it with consistent indentation."
        case .base64: return "Encode plain text to Base64, or decode a Base64 string back to text."
        case .jwt: return "Inspect a JWT's header and payload claims - no signature verification."
        case .timestamp: return "Convert a Unix epoch to a human-readable date, and back."
        case .diff: return "Compare two blocks of text side by side, with word-level highlighting."
        case .cert: return "Paste a PEM certificate to see its subject, issuer, validity, serial, and SANs."
        case .cron: return "Paste a cron expression to see what it means in plain English and its next run times."
        case .resource: return "Convert CPU millicores/cores and Kubernetes memory quantities between units."
        case .stackLookout: return "Browse what a stack created in an AWS emulator, joined with Terraform state."
        }
    }

    var symbol: String {
        switch self {
        case .scratchpad: return "function"
        case .yaml: return "doc.text"
        case .json: return "curlybraces"
        case .base64: return "textformat.abc"
        case .jwt: return "key"
        case .timestamp: return "clock"
        case .diff: return "arrow.left.arrow.right"
        case .cert: return "checkmark.seal"
        case .cron: return "calendar.badge.clock"
        case .resource: return "gauge.with.dots.needle.50percent"
        case .stackLookout: return "binoculars"
        }
    }

    var tint: HelmTint {
        switch self {
        case .scratchpad: return .accent
        case .yaml: return .info
        case .json: return .warn
        case .base64: return .good
        case .jwt: return .violet
        case .timestamp: return .accent
        case .diff: return .neutral
        case .cert: return .good
        case .cron: return .info
        case .resource: return .warn
        // Teal, the hue of Stack Lookout's own mark.
        case .stackLookout: return .accent
        }
    }
}

final class ToolsController: NSViewController, DaylightDrillActions, TabShortcutHandling {

    private var theme: HelmTheme = ThemeManager.shared.theme

    /// Set by `AppShellController` - "re-read my subtitle". The drill header
    /// belongs to the shell; a page writing into it directly is how two owners
    /// of one view start disagreeing.
    var onDrillSubtitleChanged: (() -> Void)?

    // MARK: Drill header (Daylight §6.4)

    /// Deliberately empty, for the reason §6.13 gives Console: this page keeps
    /// its actions in its own toolbar, one row below the header, and hoisting
    /// a copy of New Tab up there would be the same control twice a few points
    /// apart - which is the duplication §6.4 exists to remove. With no tab
    /// open the toolbar is collapsed and the landing grid *is* the action, so
    /// there is nothing to hoist then either.
    var drillHeaderActions: [NSView] { [] }

    /// §6.4's "`caption()` subtitle with live numbers", counted from the same
    /// `tabs` array the strip below renders - so the header and the strip
    /// cannot disagree.
    ///
    /// It also absorbs the page's own former caption. That label said
    /// "Everyday DevOps utilities - everything runs locally, nothing leaves
    /// this machine", one row under a header already reading "Tools / Nine
    /// offline utilities" - §6.4's duplicate-title defect exactly. The claim
    /// worth keeping from it survives here; the label is gone.
    ///
    /// "Local" rather than "offline" since Stack Lookout joined: it reads an
    /// emulator on this Mac over loopback and runs the captain's own
    /// Terraform, so "offline" was no longer the precise word, and "nothing
    /// leaves this machine" still is (a remote endpoint is opt-in, per
    /// project, with a warning before each run).
    var drillHeaderSubtitle: String? {
        let utilities = "\(ToolKind.allCases.count) local utilities"
        guard !tabs.isEmpty else { return "\(utilities) \u{00B7} nothing open" }
        let open = tabs.count == 1 ? "1 open" : "\(tabs.count) open"
        if let current = currentTab, !pickerShowing {
            return "\(utilities) \u{00B7} \(open) \u{00B7} \(current.name)"
        }
        return "\(utilities) \u{00B7} \(open)"
    }

    // MARK: Tabs

    private var tabs: [ToolInstance] = []
    private var currentTab: ToolInstance?
    /// True when the landing-grid picker is what's on screen, rather than a
    /// tab's panel - true whenever there are no open tabs, or right after
    /// the tab bar's "+" is clicked.
    private var pickerShowing = true

    // MARK: Chrome

    /// The shared page toolbar (Phase 7). This bar's own comment used to say
    /// it mirrored `ConsoleController.buildTabBar` - it was a hand-copied 42pt
    /// `NSView` plus its own separator, with nothing enforcing the two staying
    /// in step. Both pages now build the same `HelmPageToolbar`.
    private let tabBar = HelmPageToolbar()
    private let tabsStack = NSStackView()
    private var plusButton: HelmButton!

    private let gridContainer = NSStackView()
    private var pageStack: NSStackView!
    private var scrollView: NSScrollView!

    // Re-themed collections for the landing grid only (each open tab themes
    // itself via `ToolInstance.applyTheme`).
    private var cardIconTiles: [IconTileView] = []
    private var cardBorderViews: [HoverHighlightView] = []
    private var mutedLabels: [NSTextField] = []

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 720))
        root.wantsLayer = true
        view = root

        buildTabBar()

        gridContainer.orientation = .vertical
        gridContainer.alignment = .leading
        gridContainer.spacing = 10
        gridContainer.translatesAutoresizingMaskIntoConstraints = false
        rebuildGrid()

        // S03: the page frame - scroll, flipped document, gutter and the
        // first-content line - is `HelmPageScaffold`'s.
        let scaffold = HelmPageScaffold(spacing: 14, bottomInset: Self.pageBottomInset)
        root.addSubview(scaffold)
        NSLayoutConstraint.activate([
            scaffold.topAnchor.constraint(equalTo: tabBar.bottomAnchor),
            scaffold.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scaffold.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scaffold.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        for block in [gridContainer] { scaffold.addContent(block) }
        let stack = scaffold.stack
        pageStack = stack
        scrollView = scaffold.scrollView

        // Rebuild the grid's column count whenever the window resizes - a
        // live resize (drag or `setContentSize`) doesn't reliably re-invoke
        // this child view controller's own `viewDidLayout()` (only the
        // window's own content view controller is guaranteed that hook, and
        // this page is a body child of `AppShellController`, not that
        // controller itself), so this listens for the window's own resize
        // notification instead, registered lazily once the view actually has
        // a window (`viewDidAppear`).
        NotificationCenter.default.addObserver(self, selector: #selector(containerWidthMayHaveChanged), name: NSWindow.didResizeNotification, object: nil)

        ThemeManager.shared.observe { [weak root, weak self] theme in
            root?.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
            root?.layer?.backgroundColor = HelmTheme.nsColor(theme.backgroundHex).cgColor
            self?.theme = theme
            self?.applyTheme()
        }

        // Every open tab's monospace text follows the same font-size source
        // terminal tabs do (`fm/cockpit-tools-page-ui-polish`) - a change
        // from Settings' presets while a Tools tab is already open updates
        // it live, not just at next construction.
        FontSizeManager.shared.observe { [weak self] size in
            for tab in self?.tabs ?? [] { tab.applyFontSize(size) }
        }

        showPicker()
        applyTheme()
    }

    private let scrollMemory = HelmScrollMemory()

    /// The space under the last block, which a viewport-filling tab leaves.
    private static let pageBottomInset: CGFloat = 20
    /// The shortest a viewport-filling tab gets before the page scrolls.
    static let filledTabMinimumHeight: CGFloat = 520

    override func viewWillDisappear() {
        super.viewWillDisappear()
        scrollMemory.remember(scrollView)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        // P3: keep the captain's place unless the page changed (`HelmScrollMemory`).
        scrollMemory.restore(scrollView) { scrollToTop() }
    }

    /// FA-UX-11: a page first laid out in the shell gets neither a
    /// `viewDidAppear` nor a window resize, so the grid built in `loadView`
    /// (before the page had a width) stood. Measured at a 756pt window: three
    /// plates squeezed under their 255pt least. The rebuild is deferred a
    /// turn, out of this layout pass, and only runs when the width moved.
    override func viewDidLayout() {
        super.viewDidLayout()
        guard pickerShowing, abs(availableGridWidth - lastGridWidth) > 1 else { return }
        DispatchQueue.main.async { [weak self] in self?.containerWidthMayHaveChanged() }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // The grid's very first build (in `loadView`) happens before the view
        // has a real width to measure, so it falls back to a guess - refine
        // it against the real width the moment the view is actually on
        // screen, rather than waiting for the first resize.
        containerWidthMayHaveChanged()
    }

    /// Real container width the grid last laid itself out against -
    /// `rebuildGrid()` re-runs whenever this drifts by more than a point, so
    /// resizing the window live re-flows the column count instead of it
    /// being fixed at launch size.
    private var lastGridWidth: CGFloat = 0

    @objc private func containerWidthMayHaveChanged(_ note: Notification? = nil) {
        if let note, let win = note.object as? NSWindow, win !== view.window { return }
        // Root-caused perf regression (fm/cockpit-tools-yaml-order-perf-fix -
        // see that PR for the live measurements): this handler is registered
        // globally (`object: nil`) and used to force a full Auto Layout
        // resolve of `view`'s ENTIRE subtree on every single window resize
        // notification, unconditionally - and every open Tools tab's full
        // panel (`pageStack.addArrangedSubview(instance.view)`, see
        // `addTab`) lives as a sibling of the picker's own `gridContainer`
        // inside that same subtree, hidden but still fully participating in
        // Auto Layout. With 20 open tabs, a live window resize measured
        // ~20ms/frame here versus ~11ms/frame with 0 tabs open - and that
        // cost was paid on EVERY resize regardless of whether Tools was even
        // the visible destination, since nothing gated it on visibility. The
        // column count this method computes only matters while the picker's
        // grid is actually on screen, so skip the forced layout and the
        // rebuild entirely otherwise - resizing while on another page, or
        // while looking at a specific open tab rather than the picker, no
        // longer touches this page's (potentially large) subtree at all.
        guard !view.isHidden, pickerShowing else { return }
        // Force Auto Layout to fully resolve the new window size down
        // through `content`/`pageStack`/`gridContainer`'s width chain before
        // reading it back - the resize notification can otherwise fire
        // slightly ahead of that propagation finishing.
        view.layoutSubtreeIfNeeded()
        let width = availableGridWidth
        guard width > 0, abs(width - lastGridWidth) > 1 else { return }
        lastGridWidth = width
        rebuildGrid()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func scrollToTop() {
        scrollView?.contentView.scroll(to: .zero)
        scrollView?.reflectScrolledClipView(scrollView.contentView)
    }

    // MARK: Tab bar chrome (the shared `HelmPageToolbar`, as in Console)

    private func buildTabBar() {
        view.addSubview(tabBar)

        tabsStack.orientation = .horizontal
        tabsStack.spacing = 4
        tabsStack.alignment = .centerY
        tabsStack.translatesAutoresizingMaskIntoConstraints = false
        tabBar.setLeading(tabsStack)

        plusButton = HelmPageToolbar.iconButton(symbol: "plus",
                                                tooltip: "New Tool Tab",
                                                target: self,
                                                action: #selector(newShellTab))

        NSLayoutConstraint.activate([
            tabBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tabBar.topAnchor.constraint(equalTo: view.topAnchor),
        ])
        // The starting state is zero tabs, and `refreshTabBar()` (the only
        // other caller) does not run until the first add - so set it here too
        // or the strip ships visible-but-empty, which is the exact thing the
        // audit flagged.
        updateTabBarVisibility()
    }

    /// Shows the tab strip only when there is at least one open tab.
    ///
    /// Audit §4.8: with no tool tab open, this bar sat above the landing grid
    /// as dead chrome - a strip whose only content was a "+" that opens the
    /// picker already filling the page. Clicking a card on that same landing
    /// grid still opens a new tab regardless, and the strip reappears with it.
    private func updateTabBarVisibility() {
        tabBar.setCollapsed(tabs.isEmpty)
    }

    private func refreshTabBar() {
        for v in tabsStack.arrangedSubviews {
            tabsStack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        for tab in tabs {
            tabsStack.addArrangedSubview(tab.chip)
        }
        tabsStack.addArrangedSubview(plusButton)
        updateTabBarVisibility()
        styleChips()
    }

    // MARK: Landing grid <-> tab panel swap

    /// A real wrapping grid, sized to the space `gridContainer` actually has -
    /// the fixed `columnsPerRow = 3` + a hardcoded `268pt` card width this
    /// replaced (`fm/cockpit-tools-page-ui-polish`) hugged the left edge on
    /// any window wider than ~900pt, since neither the column count nor the
    /// card width ever responded to the container's real width. Measured live
    /// (a temporary debug probe, `FM_DEBUG_TOOLS_GRID=1`) before this fix:
    /// at a 1220pt window the container was 1120pt wide but 3 fixed 268pt
    /// cards only filled 824pt of it (~300pt wasted); at 1600pt the same 3
    /// fixed-width cards filled 824pt of a 1500pt container (~700pt wasted).
    /// `containerWidthMayHaveChanged()` calls this again whenever
    /// `gridContainer`'s width changes, so resizing the window re-flows the
    /// column count live.
    ///
    /// The column-count / card-width / partial-last-row-padding math this page
    /// worked out is no longer *here*: Phase 7 lifted it into
    /// `HelmResponsiveGrid` (audit §4.8 called this "the best card grid in the
    /// app", which is precisely why it should not be a private copy). Docs had
    /// already hand-ported it once, and Settings' theme grid had *not* - it
    /// kept a fixed 4-column chunk that left the audit's ragged 4/2/4/2 last
    /// row. All three now call one definition; this page keeps only what is
    /// genuinely its own, the card itself.
    private static let minCardWidth: CGFloat = 300
    private static let cardPadding: CGFloat = 16

    /// §6.1's own grid minimum, used for the Daylight plate path. A module
    /// plate carries less horizontal chrome than the pre-Daylight card (no
    /// side-by-side tile and text column - the tile sits above), so it reads
    /// well one step narrower and nine of them flow into fewer ragged rows.
    private static let minPlateWidth: CGFloat = 255
    private static let plateSpacing: CGFloat = 16

    /// How many lines a plate's description may take.
    ///
    /// `HelmModuleCard`'s own default is 2, which suits a canvas widget
    /// summarising something. A tool plate's note *is* the tool's one-sentence
    /// description, and two lines truncated most of the nine at a real column
    /// width. Four fits inside `HelmModuleCard.standardHeight`'s body area
    /// with room to spare, which `DaylightDrillPageSlice6SelfTest` measures
    /// rather than assumes.
    ///
    /// UI-58 suggested two. Kept at four, because two is what this note
    /// records as truncating: the longest description at the narrowest
    /// column and the largest text scale needs three.
    private static let plateNoteLines = 4

    /// Whether the grid currently on screen was built as Daylight plates.
    ///
    /// The two paths build genuinely different views, so a theme change that
    /// crosses the Daylight boundary has to rebuild rather than re-theme -
    /// `applyTheme` checks this. Within one palette family nothing rebuilds.
    private var lastGridWasDaylight = ThemeManager.shared.theme.isDaylight

    /// The width the grid may fill: the clip view's, less the page's gutter.
    ///
    /// FA-UX-11. Not `gridContainer`'s own width, which its rows decide: each
    /// row is tied to the container, so a three-plate row built at a wide
    /// window held the container three plates wide after the window
    /// narrowed, and the rebuild read that back and kept three columns.
    /// Measured at a 756pt window, the third column ran past the window's
    /// edge. The same circularity as gotcha (22), one level out. Before the
    /// page has a scroll view (the first build, in `loadView`) the
    /// container's own guess stands.
    private var availableGridWidth: CGFloat {
        guard let clip = scrollView?.contentView, clip.bounds.width > 0 else { return gridContainer.frame.width }
        let insets = HelmPageScaffold.contentInsets
        return max(0, clip.bounds.width - insets.left - insets.right)
    }

    /// - Parameter width: the width to lay out against, for the leak probe;
    ///   `nil` measures it.
    private func rebuildGrid(width: CGFloat? = nil) {
        for v in gridContainer.arrangedSubviews {
            gridContainer.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        cardIconTiles.removeAll()
        cardBorderViews.removeAll()
        mutedLabels.removeAll()

        let daylight = theme.isDaylight
        lastGridWasDaylight = daylight
        let rows = HelmResponsiveGrid.rows(ToolKind.allCases,
                                           containerWidth: width ?? availableGridWidth,
                                           minItemWidth: daylight ? Self.minPlateWidth : Self.minCardWidth,
                                           spacing: daylight ? Self.plateSpacing : HelmResponsiveGrid.spacing,
                                           // PF2: `toolCard` builds a
                                           // `HelmModuleCard`, which is
                                           // content-sized now.
                                           equalHeights: true) { kind, width in
            daylight ? self.toolPlate(kind) : self.toolCard(kind, width: width)
        }
        for row in rows {
            gridContainer.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: gridContainer.widthAnchor).isActive = true
        }
        applyTheme()
    }

    private func showPicker() {
        pickerShowing = true
        gridContainer.isHidden = false
        for tab in tabs { tab.view.isHidden = true }
        styleChips()
        // The grid's column count is only kept up to date (via
        // `containerWidthMayHaveChanged`) while the picker is showing, so a
        // resize that happened while a tab was open instead needs to be
        // picked up now that the picker is back on screen.
        containerWidthMayHaveChanged()
    }

    private func showTab(_ tab: ToolInstance) {
        pickerShowing = false
        gridContainer.isHidden = true
        for t in tabs { t.view.isHidden = (t !== tab) }
        styleChips()
    }

    @objc private func toolCardClicked(_ sender: NSClickGestureRecognizer) {
        guard let raw = sender.view?.identifier?.rawValue, let kind = ToolKind(rawValue: raw) else { return }
        openNewTab(kind: kind)
    }

    // MARK: Landing grid plate (Daylight §7 / §6.1)

    /// §7's "landing grid uses module-style plates" - the canvas's own
    /// `HelmModuleCard`, not a second card that merely resembles it.
    ///
    /// Reusing the real component is what buys the whole §6.1 anatomy for
    /// free: the 6pt hue ribbon, the 30pt gradient tile, the resting-to-raised
    /// shadow swap on hover (with §6.1's translate skipped under Reduce
    /// Motion), one uniform card height across all nine plates, and the
    /// accessibility treatment - the plate is a `.button` labelled
    /// "<title>, <subtitle>, <chip>" because the recognizer sits on a
    /// `HoverHighlightView`. A hand-rolled copy would have had to re-derive
    /// every one of those and would drift from the hub a rail click away.
    ///
    /// The per-tool hue is this page's own existing `ToolKind.tint` mapped
    /// through `HelmDomainHue(tint:)`, so the nine plates stay as
    /// differentiated as the nine icon tiles they replace - the colour is not
    /// re-invented here, only re-expressed as a gradient.
    ///
    /// S06 of the 2026-11-17 UI/UX proposals: the plates no longer share one
    /// height across the grid. Each hugs its description (`hugsContent`), and
    /// a row matches its tallest member.
    ///
    /// No `width` parameter, unlike `toolCard`: `HelmModuleCard`'s note label
    /// wraps against whatever width the row's `.fillEqually` distribution
    /// gives it rather than needing a `preferredMaxLayoutWidth` guessed up
    /// front, which is the one thing the pre-Daylight card needed it for.
    ///
    /// **Why `HelmModuleCard` and not `HelmPlateCard`**, the sibling slice 5
    /// built for Docs' runbook grid and expected this page to share. Both of
    /// the contracts that component drops are ones this grid needs. Clicking
    /// anywhere on a tool card has opened that tool in a new tab since the page
    /// shipped, so swapping whole-card activation for an Open button would be a
    /// behaviour change rather than a restyle; a nine-item picker is precisely
    /// the case `standardHeight` exists for; and `HelmPlateCard.Content` has no
    /// body slot at all, while a tool plate's substance *is* its description -
    /// 76 to 95 characters, which a one-line truncating subtitle would cut.
    /// A runbook plate and a tool plate look alike and are not the same object.
    private func toolPlate(_ kind: ToolKind) -> NSView {
        let plate = HelmModuleCard()
        plate.configure(HelmModuleCard.Content(
            title: kind.title,
            // UI-58: no subtitle. The short name ("Scratchpad" under
            // "Scratchpad Calculator") repeated the title on every plate.
            subtitle: "",
            symbol: kind.symbol,
            hue: HelmDomainHue(tint: kind.tint),
            chip: nil,
            body: .note(kind.description, maxLines: Self.plateNoteLines)))
        plate.onOpen = { [weak self] in self?.openNewTab(kind: kind) }
        // S06: as tall as its two lines of description, not the hub's 124pt
        // floor; the grid's per-row `equalHeights` keeps each row even.
        plate.hugsContent = true
        return plate
    }

    // MARK: Landing grid card

    private func toolCard(_ kind: ToolKind, width: CGFloat) -> NSView {
        let tile = IconTileView()
        tile.configure(symbol: kind.symbol, tint: kind.tint)
        cardIconTiles.append(tile)

        let titleLabel = NSTextField(labelWithString: kind.title)
        titleLabel.setScaledFont(ofSize: 13, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        // `fm/grandline-body-width-regression-recur`: this label's own
        // `.byTruncatingTail` mode is meaningless without this - an
        // `NSTextField` defaults to `.defaultHigh` (750) horizontal
        // compression resistance, which is above
        // `NSLayoutPriorityWindowSizeStayPut` (500, AGENTS.md gotcha (13)),
        // so the label refused to compress below its own intrinsic width
        // instead of ever truncating. Once a wide window drove
        // `rebuildGrid()` to lay a row out with a long tool title at that
        // width, the title's required-ish floor got baked into this
        // (permanently-mounted, only-hidden-not-torn-down - GL-37) view's
        // own width and never shrank back down, capping every OTHER
        // destination's minimum window width via `bodyContainer`'s shared
        // required leading/trailing ties. See
        // `AppShellBodyWidthSelfTest.bodyContainerTracksWindowAcrossAllDestinations`
        // for the regression coverage across every destination, not just
        // this one.
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let descLabel = NSTextField(wrappingLabelWithString: kind.description)
        descLabel.setScaledFont(ofSize: 11)
        // Card width varies with the container (see `rebuildGrid`), so this is
        // recomputed on every rebuild rather than a fixed guess - a stale
        // `preferredMaxLayoutWidth` from a previous, differently-sized layout
        // would otherwise leave the label's computed intrinsic height wrong
        // (too tall on a wider re-flow, clipped on a narrower one).
        descLabel.preferredMaxLayoutWidth = width - Self.cardPadding * 2 - 34 - 10
        mutedLabels.append(descLabel)

        let textStack = NSStackView(views: [titleLabel, descLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 4
        textStack.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [tile, textStack])
        row.orientation = .horizontal
        row.alignment = .top
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false

        let card = HoverHighlightView()
        card.cornerRadius = 10
        card.layer?.borderWidth = 1
        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Self.cardPadding),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -Self.cardPadding),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: Self.cardPadding),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -Self.cardPadding),
        ])
        cardBorderViews.append(card)

        let click = NSClickGestureRecognizer(target: self, action: #selector(toolCardClicked(_:)))
        card.addGestureRecognizer(click)
        card.identifier = NSUserInterfaceItemIdentifier(kind.rawValue)
        return card
    }

    // MARK: Tab lifecycle

    /// "Diff" for the first open instance of a kind, "Diff 2" for the second
    /// concurrently open one, etc. - counts only currently-open tabs, so
    /// closing "Diff 2" and opening a new Diff tab reuses the name "Diff 2"
    /// rather than climbing to "Diff 3".
    private func defaultName(for kind: ToolKind) -> String {
        TabNaming.nextName(bare: kind.shortName,
                           taken: tabs.filter { $0.kind == kind }.map { $0.name })
    }

    /// The tab bar's "+": show the picker so the captain can choose which
    /// tool to open next. It does not by itself create a tab.
    ///
    /// This method's name (`newShellTab`, matching `ConsoleController`'s own
    /// method of the same name) is a holdover from when both controllers
    /// shared one Tab menu whose items dispatched through the first-
    /// responder chain by selector name rather than a declared target -
    /// that menu is gone now
    /// (`fm/grandline-console-tabs-restore-tabmenu-fix`), so the shared name
    /// no longer serves that purpose, but it's left as-is (both controllers'
    /// tab actions - new/duplicate/rename/close - keep matching names) since
    /// there's no reason to churn it and self-tests already call it directly
    /// by that name.
    @objc func newShellTab() {
        showPicker()
    }

    /// Opens a brand-new, blank tab of `kind` and selects it - the picker's
    /// card-click action, always creating a new tab even if one of this kind
    /// is already open (that's the point: independent concurrent instances).
    @discardableResult
    private func openNewTab(kind: ToolKind) -> ToolInstance {
        let name = defaultName(for: kind)
        let instance = ToolInstance(kind: kind, name: name, theme: theme, toastHost: view)
        addTab(instance)
        return instance
    }

    private func addTab(_ instance: ToolInstance) {
        let chip = TabChipView(tabID: instance.id, name: instance.name)
        let id = instance.id
        chip.onSelect = { [weak self] in self?.selectTab(id: id) }
        chip.onClose = { [weak self] in self?.closeTab(id: id) }
        chip.onDuplicate = { [weak self] in self?.duplicateTab(id: id) }
        chip.onRename = { [weak self] newName in self?.renameTab(id: id, to: newName) }
        instance.chip = chip

        tabs.append(instance)
        instance.view.isHidden = true
        pageStack.addArrangedSubview(instance.view)
        instance.view.widthAnchor.constraint(equalTo: pageStack.widthAnchor).isActive = true
        if instance.fillsViewport { fillViewport(with: instance.view) }

        refreshTabBar()
        selectTab(id: instance.id)
    }

    /// A tab whose panel is a page of its own (Stack Lookout) is as tall as
    /// the visible area rather than as tall as its content, so the page's own
    /// scrolling is the only scrolling. Both constraints sit below 500
    /// (gotcha (13)): the fill must never resize the window, and the floor
    /// only makes this page scroll in a very short window.
    private func fillViewport(with view: NSView) {
        let chrome = HelmPageScaffold.contentInsets.top + Self.pageBottomInset
        let fill = view.heightAnchor.constraint(equalTo: scrollView.contentView.heightAnchor, constant: -chrome)
        fill.priority = NSLayoutConstraint.Priority(rawValue: 450)
        let floor = view.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.filledTabMinimumHeight)
        floor.priority = NSLayoutConstraint.Priority(rawValue: 470)
        NSLayoutConstraint.activate([fill, floor])
    }

    // MARK: F2 - session restoration

    /// The open tool tabs, in a form that survives a relaunch. A tab's
    /// *content* is deliberately not recorded: a tool tab is a scratch
    /// surface, and persisting whatever was pasted into a diff or a JWT
    /// decoder would mean writing the captain's pasted material to disk for a
    /// feature that only promised to reopen the tab.
    func restorableToolTabs() -> [SessionRestoreState.ToolTab] {
        tabs.map { SessionRestoreState.ToolTab(kind: $0.kind.rawValue, name: $0.name) }
    }

    /// Reopens the tool tabs a previous run had. An unrecognised `kind` is
    /// skipped rather than guessed at, so a tool removed in a later build
    /// cannot come back as a different one.
    ///
    /// Does nothing when tabs are already open, for the same reason
    /// `ConsoleController.restoreConsoleTabs` does not: this runs at launch.
    func restoreToolTabs(_ restored: [SessionRestoreState.ToolTab]) {
        guard tabs.isEmpty, !restored.isEmpty else { return }
        for record in restored {
            guard let kind = ToolKind(rawValue: record.kind) else { continue }
            let instance = openNewTab(kind: kind)
            let trimmed = record.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { renameTab(id: instance.id, to: trimmed) }
        }
    }

    /// Write every open Scratchpad tab's text now (F9). Called when a tab
    /// closes and from the app delegate on quit - the pad's own save is
    /// debounced, and those are the two moments the debounce cannot be
    /// allowed to outlive.
    func flushScratchpads() {
        for tab in tabs { tab.flushScratchpad() }
    }

    /// ⌘D: duplicate the current tab - same kind, same input content, a new
    /// independent tab. Never copies the source tab's output; the new tab
    /// recomputes that itself once the captain acts on it.
    @objc func duplicateCurrentTab() {
        if let tab = currentTab { duplicateTab(id: tab.id) }
    }

    private func duplicateTab(id: UUID) {
        guard let src = tabs.first(where: { $0.id == id }) else { return }
        let snapshot = src.snapshotContent()
        let copy = openNewTab(kind: src.kind)
        copy.restoreContent(snapshot)
    }

    /// ⌘W: close the current tab. Closing the last tab returns to the
    /// picker - this page's equivalent of Console's "never leave the window
    /// empty," since the picker is Tools' natural empty state rather than a
    /// blank tool panel.
    @objc func closeCurrentTab() {
        if let tab = currentTab { closeTab(id: tab.id) }
    }

    private func closeTab(id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let tab = tabs[idx]
        // A closing pad writes before its view goes away (F9) - the save is
        // debounced, and closing the tab is one of the two moments that
        // debounce must not outlive.
        tab.flushScratchpad()
        pageStack.removeArrangedSubview(tab.view)
        tab.view.removeFromSuperview()
        tabs.remove(at: idx)

        if tabs.isEmpty {
            currentTab = nil
            refreshTabBar()
            showPicker()
            return
        }

        refreshTabBar()
        if currentTab === tab || currentTab == nil {
            let neighbor = tabs[min(idx, tabs.count - 1)]
            selectTab(id: neighbor.id)
        } else {
            styleChips()
        }
    }

    /// ⌘⇧R / double-click / right-click -> Rename on the current tab's chip.
    @objc func renameCurrentTab() {
        currentTab?.chip.beginRename()
    }

    private func renameTab(id: UUID, to newName: String) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = tab.name
        tab.name = trimmed.isEmpty ? defaultName(for: tab.kind) : trimmed
        // A pad is saved under its tab's name, so a rename has to carry the
        // text with it - see `ScratchpadStore`'s header.
        tab.tabWasRenamed(from: previous, to: tab.name)
        tab.chip.setName(tab.name)
        styleChips()
    }

    /// ⌘1…⌘9: select the Nth open tab (menu items carry a 1-based tag).
    ///
    /// Kept from the Tab-menu era and now unreferenced by any menu; it
    /// delegates to the same index-based method `TabKeyboardShortcuts` drives.
    @objc func selectTabByShortcut(_ sender: NSMenuItem) {
        selectTab(atIndex: sender.tag - 1)
    }

    /// `TabShortcutHandling`. Out-of-range does nothing on purpose.
    func selectTab(atIndex index: Int) {
        guard index >= 0, index < tabs.count else { return }
        selectTab(id: tabs[index].id)
    }

    /// `TabShortcutHandling`. The shape the protocol's own `selectTab(byOffset:)`
    /// needs; the wrapping arithmetic lives there, once, for both pages.
    var tabShortcutCount: Int { tabs.count }
    var tabShortcutSelectedIndex: Int? {
        guard let current = currentTab else { return nil }
        return tabs.firstIndex { $0 === current }
    }

    /// `TabShortcutHandling`. A tool tab runs no process, so there is nothing
    /// to reconnect - a deliberate no-op rather than a protocol flag every
    /// caller would have to branch on. ⌘R on this page therefore does nothing
    /// rather than doing something surprising.
    func reconnectCurrentTabIfSupported() {}

    private func selectTab(id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        currentTab = tab
        showTab(tab)
        scrollToTop()
    }

    // MARK: Theme

    private func applyTheme() {
        let muted = HelmTheme.mutedInk(theme)
        let line = HelmTheme.nsColor(theme.chromeLineHex)

        view.layer?.backgroundColor = HelmTheme.nsColor(theme.backgroundHex).cgColor
        tabBar.applyTheme(theme)

        // Crossing the Daylight boundary changes which *kind* of view the grid
        // is made of (module plates versus the pre-Daylight cards), so it is a
        // rebuild rather than a re-theme. Guarded on the boundary itself, not
        // on every theme change: switching between two of the twelve is a pure
        // recolour and must not churn nine cards. `rebuildGrid` records the new
        // value before calling back into here, so this cannot recurse.
        if theme.isDaylight != lastGridWasDaylight {
            rebuildGrid()
            return
        }

        for tile in cardIconTiles { tile.applyTheme(theme) }
        for label in mutedLabels { label.textColor = muted }
        for card in cardBorderViews {
            card.normalColor = .clear
            card.hoverColor = line.withAlphaComponent(0.18)
            card.layer?.borderColor = line.withAlphaComponent(0.5).cgColor
        }

        for tab in tabs { tab.applyTheme(theme) }
        styleChips()
    }

    #if FM_SELFTESTS
    /// Probe surface for `DaylightDrillPageSlice6SelfTest` - the two numbers
    /// its plate-fits case has to measure against rather than restate.
    static var minPlateWidthForTests: CGFloat { minPlateWidth }
    static var plateNoteLinesForTests: Int { plateNoteLines }
    var debugTabCount: Int { tabs.count }
    var debugCurrentTab: ToolInstance? { pickerShowing ? nil : currentTab }
    var debugScrollView: NSScrollView? { scrollView }
    /// Opens a new tab of `kind`, as a plate click does.
    @discardableResult
    func debugOpenTab(kind: ToolKind) -> ToolInstance { openNewTab(kind: kind) }
    /// Forces the grid through a full rebuild at a given width - the churn a
    /// live window resize causes, without needing a real drag.
    func debugRelayoutGrid(containerWidth: CGFloat) {
        gridContainer.frame.size.width = containerWidth
        rebuildGrid(width: containerWidth)
    }
    #endif

    private func styleChips() {
        // §6.4: the one choke point every tab add / close / rename / selection
        // already passes through, so the drill header's own count line cannot
        // drift from the strip it describes.
        onDrillSubtitleChanged?()
        let accent = HelmTheme.nsColor(theme.accentHex)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = ink.withAlphaComponent(0.55)
        for tab in tabs {
            let selected = !pickerShowing && tab === currentTab
            let tint = accent.withAlphaComponent(theme.mode == .dark ? 0.20 : 0.14)
            tab.chip.applyStyle(selected: selected, accent: accent, muted: muted, tint: tint)
        }
    }
}
