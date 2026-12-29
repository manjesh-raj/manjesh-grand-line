// Grand Line - native macOS app.
//
// The `.stickyBoard` destination: a freeform corkboard of draggable, colored
// sticky notes for quick thoughts (captain's own request).
//
// ## What the two reference mockups actually meant for this build
//
// The captain shared two pieces of HTML purely as visual/interaction
// inspiration, never to be embedded or reproduced literally (unlike
// Whiteboard's real, embedded Excalidraw - a genuinely different situation,
// since that one hosts a mature library rather than a from-scratch UI):
//
//   - A "detective corkboard" mockup (dark wood, red pushpins, red string,
//     torn/rotated cards, a typewriter header font).
//   - A cleaner "Sticky Board" mockup (a toolbar, a dotted-grid board,
//     draggable colored cards with a small header + "\u{2022}\u{2022}\u{2022}"
//     menu, an editable body, free positioning, a slight per-note rotation and
//     a footer note count, since dropped for the drill subtitle's own count
//     by UXP-17) - this is the interaction model this build follows,
//     built natively rather than as embedded web content.
//
// **v1 took the second one and explicitly refused the first's decoration;
// `fm/grandline-sticky-code-preview-polish` reversed half of that**, after
// the captain reviewed v1 live and asked for the detective board's own
// identity back: the typewriter case-file header, the red pins, and a real
// cork surface in a wooden frame in place of the dotted grid. So this file's
// former "no pushpins, no wood texture anywhere" note is gone, deliberately.
// What is still NOT built from that mockup: the red string between cards,
// and torn/ragged card edges.
//
// A third reference arrived with that pass and outranks both: a plain photo
// of a real corkboard in a wooden picture frame. It is the authoritative
// colour/material direction for the board surface - tan/brown flecked cork,
// **not** the detective mockup's green felt (see `StickyBoardModels.swift`'s
// `StickyBoardCork` for the contradiction that resolved and how).
//
// ## What v1 deliberately does not build
//
// A checklist/checkbox variant of a note's body (the reference's note #3) is
// explicitly a "nice to have if cheap" in the brief; it is not cheap to build
// correctly alongside real drag mechanics and persistence in one pass, so v1
// ships plain multi-line text only - the captain's own spec calls this
// sufficient. A second, related "plain notebook/journal" feature is
// explicitly OUT of scope here - the captain is still deciding whether Sticky
// Board alone covers that need; do not build it as part of touching this
// file.
//
// ## Persistence and theming
//
// See `StickyBoardStore.swift`'s header for the git-sync story (a genuinely
// new, dedicated `GrandLineDocs/sticky-board/` folder, sharing
// `ShiftGitSync.shared`'s clone the same way `DocsRunbookGitSync` already
// does). Colour here is **three** categories, not two - board chrome follows
// the active `HelmTheme`, the cork and its wood frame are literal hues chosen
// by light/dark *mode*, and a note's paper is one literal value in all 14
// themes. `StickyBoardModels.swift`'s header is the authority on which is
// which; conflating any two of them is how this feature breaks.
//
// `applyTheme()` also forces `view.appearance`, which is not optional
// decoration: without it every system-semantic colour in this subtree
// (scrollers, the title field's editor, the overflow menu) follows the OS's
// light/dark rather than the app's, and the page re-themes only halfway. That
// omission was the captain's own "Sticky Board doesn't re-theme properly"
// report; see `ThemeManager.swift`'s checklist item 2.

import AppKit

final class StickyBoardController: NSViewController, DaylightDrillActions, NSTextFieldDelegate {

    private var theme: HelmTheme = ThemeManager.shared.theme
    /// This page's store.
    ///
    /// Internal rather than private so ⌘K's provider can read the **same**
    /// instance (audit §6.5b). GL-23's lesson applies directly here: this
    /// store caches its notes *and* writes them, so a second instance would
    /// both serve stale rows to the palette and become a second writer to one
    /// file - unlike the read-through-on-demand stores (`DocsRunbookStore`)
    /// where an independent copy is genuinely free.
    ///
    /// PERF-01: the shell builds it and hands it in, so the canvas, ⌘K, the
    /// crew and the widgets can read it while this page is still unbuilt.
    /// The default keeps a page built on its own (a suite) working.
    let store: StickyBoardStore

    init(store: StickyBoardStore = StickyBoardStore()) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Daylight §7's card around a scrollable content surface - the same
    /// treatment `WhiteboardController.canvasCard`/Docs' playbook card use.
    private let boardCard = NSView()
    private static let cardInset: CGFloat = HelmMetrics.s3

    private let scrollView = NSScrollView()
    private let canvas = StickyBoardCanvasView(frame: NSRect(origin: .zero, size: StickyBoardMetrics.canvasSize))


    // MARK: The board's own case-file header
    //
    // **A deliberate, documented exception to this app's "a page never
    // repeats its own destination name" convention** (Daylight §6.4 - the
    // shared drill header already names the destination, and Review/Docs/
    // Health were each corrected for exactly this duplication). The captain
    // asked for it explicitly and by name: the board is meant to read as a
    // detective's case file, and the typewriter title plus the "ACTIVE" pill
    // ARE that identity. This one *was* deliberately kept well under the 20pt
    // hero floor `DaylightDrillPageSelfTest` polices - `fm/grandline-sticky-
    // board-header-size-3x` is the captain's own explicit, second exception
    // on top of the first: he reviewed the smaller header live and asked for
    // it at roughly 3x its point size, since a case-file header this small
    // read as an afterthought next to the board rather than the identity it
    // is meant to be. `DaylightDrillPageSelfTest`'s general hero-floor sweep
    // never covered Sticky Board to begin with (it only visits Review and
    // Tasks); the guard this page actually had to answer to was its own,
    // narrower one in `StickyBoardViewSelfTest.checkBoardHeader` - updated in
    // the same commit to assert the new, sanctioned size instead of quietly
    // widening or deleting it. `buildBoardHeader()`'s own constraints changed
    // to match: the title now drives the header's own height (it used to be
    // the other way around, with the small "ACTIVE" pill's fixed 16pt height
    // setting the header's height and the title merely centred inside it,
    // which only worked because the title was smaller than the pill's box).
    ///
    /// **Sk-1 (the five-screen redesign board, `data/grandline-page-
    /// redesign-options/`) replaced that 45pt title** with a typewritten
    /// case tag pinned to the cork: a small "CASE FILE" kicker, the board's
    /// name - which the captain can now rename, where it used to be a
    /// literal - and a meta line holding the status stamp, the counts and the
    /// sync state the page's grey subtitle line used to repeat. The identity
    /// stays (typewriter, pin, paper on cork); the loudest thing in the app
    /// does not. The tag is paper, so like a note's paper it is one literal
    /// colour in every theme and its ink is measured against it.
    private let boardHeader = NSView()
    private let caseKicker = NSTextField(labelWithString: "CASE FILE")
    /// The board's name, editable in place. Persisted per machine
    /// (`caseTitleKey`); an emptied name goes back to the default.
    private let boardTitle = NSTextField(string: "")
    private let caseMeta = NSTextField(labelWithString: "")
    private let casePin = NSView()
    private let statusPill = NSView()
    private let statusDot = NSView()
    private let statusLabel = NSTextField(labelWithString: "")
    /// Sk-1's floating pill: New note and the colour filter, over the cork's
    /// foot. It does not scroll with the canvas.
    private let floatingBar = StickyBoardFloatingBar()
    /// Where the board's toasts land: a click-through view whose foot is
    /// just above the floating pill, so an Undo never sits on the pill's
    /// colours and search (a toast in the page's own view did, on main too).
    private let toastHost = StickyBoardToastHost()
    /// The colour the board is filtered to, or `nil` for every note. Not
    /// persisted: a filter left on across a relaunch would read as notes gone
    /// missing.
    private(set) var colourFilter: StickyNoteColor?

    static let caseTitleKey = "fm.stickyBoard.caseTitle"
    static let defaultCaseTitle = "My thoughts"
    /// The tag's paper and its ink: one literal pair in every theme, as a
    /// note's paper is (`StickyBoardModels.swift`'s third colour category).
    static let casePaperHex = "F6F1E4"
    static let caseInkHex = "2B2216"

    private var overlay: HelmEmptyState?
    /// Which of the two empty states `overlay` currently holds - see
    /// `updateOverlay`.
    private var overlayIsArchiveCopy = false
    private let overlayContainer = NSView()

    private var noteViews: [String: StickyNoteView] = [:]

    private lazy var newNoteButton = HelmPageToolbar.labeledButton(
        symbol: "plus", title: "New Note",
        tooltip: "Add a new sticky note to the board",
        target: self, action: #selector(newNoteTapped))

    /// Review #3's UX10: "no archive/done […] it is beautiful and currently a
    /// dead end after ~12 notes."
    ///
    /// The archive is the *same board*, showing the other set - not a second
    /// view, a drawer or a list. Notes keep their colour, their size and their
    /// own position, so putting one back is putting it back where it was, and
    /// this page gains no second rendering of a sticky note.
    private lazy var archiveButton = HelmPageToolbar.labeledButton(
        symbol: "archivebox", title: "Archive",
        tooltip: "Show archived notes",
        target: self, action: #selector(archiveToggleTapped))

    /// Which set the board is drawing.
    private var showingArchive = false
    /// The live sync state, observed from the store's own sync (B13). Seeded
    /// `.synced` the way Notebook and Reading List seed theirs - the observer
    /// fires with the current value the moment it is registered.
    private var syncStatus: StickyBoardGitSync.Status = .synced

    /// The notes the board should currently draw.
    private var visibleNotes: [StickyNote] {
        showingArchive ? store.archivedNotes : store.activeNotes
    }

    /// Raised with a note the captain asked to promote - UX10's "Make a task".
    ///
    /// Forwarded to `AppShellController`, which owns the task store: this page
    /// has never known what a `ShiftStore` is, and the promotion is not a
    /// reason to teach it (the same forward-don't-own rule every other
    /// cross-destination action in this app follows).
    var onMakeTaskFromNote: ((StickyNote) -> Void)?

    // MARK: Drill header (Daylight §6.4)

    var onDrillSubtitleChanged: (() -> Void)?

    var drillHeaderActions: [NSView] { [archiveButton, newNoteButton] }

    var drillHeaderSubtitle: String? {
        // UX10: the count follows the set on screen, or the subtitle would
        // claim "12 notes" over an archive holding two.
        let count = visibleNotes.count
        let noun = count == 1 ? "1 note" : "\(count) notes"
        if store.isInFailedLoadState {
            return "\(noun) \u{00B7} the saved file couldn't be read - see the backed-up copy"
        }
        // FA-UX-03: where the notes are saved is the header's sync chip.
        if showingArchive { return "\(noun) archived" }
        let archived = store.archivedNotes.count
        let archiveNote = archived == 0 ? "" : " \u{00B7} \(archived) archived"
        // R5-UX-10: the board's own hint, kept for the first few notes.
        return QuietHint.line("\(noun)\(archiveNote)", count: count,
                              hint: "\u{2318}N adds a note, drag one to move it")
    }


    // MARK: Lifecycle

    override func loadView() {
        // FA-UX-06: redraw when one comes back from the Trash.
        TrashRestorer.observeRestores(owner: self, of: [.stickyNote]) { [weak self] _, _ in self?.showRestoredNotes() }
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
        root.wantsLayer = true
        view = root

        boardCard.translatesAutoresizingMaskIntoConstraints = false
        boardCard.wantsLayer = true
        boardCard.layer?.masksToBounds = true
        root.addSubview(boardCard)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        // Opaque, and filled with the cork base: the canvas is larger than
        // any realistic viewport so it normally covers this entirely, but a
        // window wider than the canvas (or the frame between a resize and the
        // next redraw) would otherwise show a strip of page background
        // through the middle of a corkboard.
        scrollView.drawsBackground = true
        scrollView.borderType = .noBorder
        scrollView.documentView = canvas
        boardCard.addSubview(scrollView)

        // Sk-1: the cork's own corners are rounded inside the thin frame.
        scrollView.wantsLayer = true
        scrollView.layer?.cornerRadius = Self.corkCornerRadius
        scrollView.layer?.masksToBounds = true

        buildBoardHeader()
        boardCard.addSubview(boardHeader)
        floatingBar.onNewNote = { [weak self] in self?.newNoteTapped() }
        floatingBar.onPickColour = { [weak self] colour in self?.setColourFilter(colour) }
        floatingBar.onSearch = { [weak self] words in self?.setSearch(words) }
        floatingBar.onTidy = { [weak self] in self?.tidy() }
        floatingBar.onPickType = { [weak self] type in self?.setBoardType(type) }
        boardCard.addSubview(floatingBar)
        boardCard.addSubview(toastHost)

        overlayContainer.translatesAutoresizingMaskIntoConstraints = false
        overlayContainer.isHidden = true
        boardCard.addSubview(overlayContainer)

        NSLayoutConstraint.activate([
            boardCard.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: Self.cardInset),
            boardCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -Self.cardInset),
            // S03: the page frame's first-content line.
            HelmPageScaffold.pinFirstContent(boardCard, in: root),
            // UXP-17: the board runs to the page's foot. A footer under it
            // read "0 notes" right below a drill subtitle that already said
            // "0 notes · saved on this machine".
            boardCard.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -Self.cardInset),

            // Inset on all four sides by the frame width, so `boardCard`'s own
            // fill shows as a wood picture-frame band around the cork. The
            // frame belongs on the CARD, not the canvas: the canvas scrolls,
            // and a frame that scrolled away with it would not be a frame.
            scrollView.leadingAnchor.constraint(equalTo: boardCard.leadingAnchor, constant: StickyBoardCork.frameWidth),
            scrollView.trailingAnchor.constraint(equalTo: boardCard.trailingAnchor, constant: -StickyBoardCork.frameWidth),
            scrollView.topAnchor.constraint(equalTo: boardCard.topAnchor, constant: StickyBoardCork.frameWidth),
            scrollView.bottomAnchor.constraint(equalTo: boardCard.bottomAnchor, constant: -StickyBoardCork.frameWidth),

            // Pinned over the cork's top-left, inside the frame band.
            boardHeader.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: HelmMetrics.s5),
            boardHeader.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: HelmMetrics.s4),

            // Sk-1: New note and the colour filter float over the cork's foot.
            floatingBar.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            floatingBar.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -HelmMetrics.s4),
            toastHost.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            toastHost.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            toastHost.topAnchor.constraint(equalTo: scrollView.topAnchor),
            toastHost.bottomAnchor.constraint(equalTo: floatingBar.topAnchor,
                                              constant: Toast.bottomInset - HelmMetrics.s2),

            overlayContainer.leadingAnchor.constraint(equalTo: boardCard.leadingAnchor),
            overlayContainer.trailingAnchor.constraint(equalTo: boardCard.trailingAnchor),
            overlayContainer.topAnchor.constraint(equalTo: boardCard.topAnchor),
            overlayContainer.bottomAnchor.constraint(equalTo: boardCard.bottomAnchor),
        ])

        ThemeManager.shared.observe { [weak self] theme in
            self?.theme = theme
            self?.applyTheme()
        }

        observeSyncStatus()
        rebuildNoteViews()
        applyTheme()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        // Findings 3.3/4.6: the store's text/title writes are debounced, so
        // the way out of the destination is one of the three places anything
        // still queued has to reach disk (the others are a field giving up
        // focus, and app termination). Without this, navigating away within
        // `StickyBoardStore.persistDebounce` of the last keystroke would lose
        // it - which is the trade a debounce always makes, and the reason it
        // is only ever paired with real flush points.
        store.flushPendingWrite()
    }

    /// Called by the app delegate on quit, so the last few characters typed
    /// before ⌘Q are written and committed like every other edit - the same
    /// contract `CodePreviewController.shutdown()` carries for the same
    /// reason.
    func shutdown(deadline: DispatchTime) {
        // The local YAML write first, synchronously: that is the captain's
        // actual note data, and it must be on disk before anything else is
        // allowed to give up on a budget.
        store.flushPendingWrite()
        // Audit 2 §4.3: the git half goes through the bounded, serial-queue
        // flush rather than running `commitAndPushNow()` on this thread. See
        // `StickyBoardGitSync.flushForTerminationNow()` for why - in short,
        // this runs on the main thread inside `applicationWillTerminate`,
        // and the direct call both raced sibling commits against the shared
        // working tree and could hold ⌘Q on a real network push.
        _ = store.gitSync?.flushForTerminationNow(deadline: deadline)
    }

    /// B13: the page's own subtitle is a claim about the sync, so it has to
    /// be told when the sync's state changes. GL-24 - this repaints, it never
    /// fetches.
    private func observeSyncStatus() {
        store.gitSync?.observeStatus { [weak self] status in
            guard let self else { return }
            self.syncStatus = status
            // Sk-1: the case tag's meta line says the sync state too.
            if self.isViewLoaded { self.applyBoardHeaderTheme() }
            self.onDrillSubtitleChanged?()
        }
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        // A relaunch or a git pull elsewhere in the app could have changed
        // the file on disk since this destination last mounted - reload and
        // reconcile the view tree with whatever the store now says, rather
        // than trusting a possibly-stale in-memory snapshot from first load.
        //
        // P11: read off the main thread; the board keeps the notes it has until
        // the read lands, then rebuilds from it.
        store.reloadAllInBackground { [weak self] in
            self?.rebuildNoteViews()
            self?.onDrillSubtitleChanged?()
        }
        onDrillSubtitleChanged?()
    }

    /// The case tag's measurements.
    static let caseTitleSize: CGFloat = 22
    static let caseTagInsets = NSEdgeInsets(top: 11, left: 16, bottom: 10, right: 16)
    static let stampDotSide: CGFloat = 6
    static let casePinSide: CGFloat = 14

    /// The board's saved name, or the default.
    static var savedCaseTitle: String {
        let saved = AppDefaults.store.string(forKey: caseTitleKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (saved?.isEmpty ?? true) ? defaultCaseTitle : saved ?? defaultCaseTitle
    }

    /// Sk-1's case tag: paper pinned to the cork, with the kicker, the
    /// board's name and a meta line of stamp, counts and sync.
    private func buildBoardHeader() {
        boardHeader.translatesAutoresizingMaskIntoConstraints = false
        boardHeader.wantsLayer = true
        boardHeader.layer?.masksToBounds = false
        // Paper: the smallest step on the scale, a corner rather than a curve.
        boardHeader.layer?.cornerRadius = HelmMetrics.s0
        boardHeader.layer?.shadowOpacity = 0.28
        boardHeader.layer?.shadowRadius = 7
        boardHeader.layer?.shadowOffset = CGSize(width: 0, height: -3)
        boardHeader.setAccessibilityElement(true)
        boardHeader.setAccessibilityRole(.group)

        caseKicker.font = StickyFont.typewriter(HelmType.scaled(10.5))
        caseKicker.setAccessibilityElement(false)
        boardTitle.font = StickyFont.typewriter(HelmType.scaled(Self.caseTitleSize))
        boardTitle.isBordered = false
        boardTitle.drawsBackground = false
        boardTitle.focusRingType = .exterior
        boardTitle.lineBreakMode = .byTruncatingTail
        boardTitle.cell?.usesSingleLineMode = true
        // Gotcha (19): a persisted field commits on focus loss as well as on
        // Return, so the delegate carries the commit.
        boardTitle.delegate = self
        boardTitle.stringValue = Self.savedCaseTitle
        boardTitle.toolTip = "Rename this board"
        boardTitle.setAccessibilityLabel("Board name")
        caseMeta.font = .systemFont(ofSize: HelmType.scaled(11.5), weight: .semibold)
        caseMeta.lineBreakMode = .byTruncatingTail
        caseMeta.setAccessibilityElement(true)
        // FA-O-04: forced to be an element, a label reported no role at all
        // (AXUnknown, measured), so VoiceOver had nothing to call it.
        caseMeta.setAccessibilityRole(.staticText)
        for view in [caseKicker, boardTitle, caseMeta, statusPill, statusDot, statusLabel, casePin] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        for label in [caseKicker, boardTitle, caseMeta] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        boardHeader.addSubview(caseKicker)
        boardHeader.addSubview(boardTitle)
        boardHeader.addSubview(statusPill)
        boardHeader.addSubview(caseMeta)
        boardHeader.addSubview(casePin)

        // The stamp: a small box inked in the state's colour.
        statusPill.wantsLayer = true
        statusPill.layer?.cornerRadius = HelmMetrics.s1
        statusPill.layer?.borderWidth = 1.5
        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = Self.stampDotSide / 2
        statusPill.addSubview(statusDot)
        statusLabel.font = .systemFont(ofSize: HelmType.scaled(9.5), weight: .heavy)
        statusPill.addSubview(statusLabel)

        casePin.wantsLayer = true
        casePin.layer?.cornerRadius = Self.casePinSide / 2
        casePin.layer?.borderWidth = 1
        casePin.setAccessibilityElement(false)

        let i = Self.caseTagInsets
        NSLayoutConstraint.activate([
            caseKicker.leadingAnchor.constraint(equalTo: boardHeader.leadingAnchor, constant: i.left),
            caseKicker.topAnchor.constraint(equalTo: boardHeader.topAnchor, constant: i.top),
            caseKicker.trailingAnchor.constraint(lessThanOrEqualTo: boardHeader.trailingAnchor, constant: -i.right),
            // The field's text sits on the kicker's left edge.
            boardTitle.leadingAnchor.constraint(equalTo: boardHeader.leadingAnchor, constant: i.left - 2),
            boardTitle.trailingAnchor.constraint(equalTo: boardHeader.trailingAnchor, constant: -i.right),
            boardTitle.topAnchor.constraint(equalTo: caseKicker.bottomAnchor, constant: HelmMetrics.s1),
            boardTitle.widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
            boardTitle.widthAnchor.constraint(lessThanOrEqualToConstant: 320),
            statusPill.leadingAnchor.constraint(equalTo: boardHeader.leadingAnchor, constant: i.left),
            statusPill.topAnchor.constraint(equalTo: boardTitle.bottomAnchor, constant: 4),
            statusPill.heightAnchor.constraint(equalToConstant: 17),
            statusPill.bottomAnchor.constraint(equalTo: boardHeader.bottomAnchor, constant: -i.bottom),
            statusDot.leadingAnchor.constraint(equalTo: statusPill.leadingAnchor, constant: 5),
            statusDot.centerYAnchor.constraint(equalTo: statusPill.centerYAnchor),
            statusDot.widthAnchor.constraint(equalToConstant: Self.stampDotSide),
            statusDot.heightAnchor.constraint(equalToConstant: Self.stampDotSide),
            statusLabel.leadingAnchor.constraint(equalTo: statusDot.trailingAnchor, constant: 4),
            statusLabel.trailingAnchor.constraint(equalTo: statusPill.trailingAnchor, constant: -6),
            statusLabel.centerYAnchor.constraint(equalTo: statusPill.centerYAnchor),
            caseMeta.leadingAnchor.constraint(equalTo: statusPill.trailingAnchor, constant: 8),
            caseMeta.centerYAnchor.constraint(equalTo: statusPill.centerYAnchor),
            caseMeta.trailingAnchor.constraint(lessThanOrEqualTo: boardHeader.trailingAnchor, constant: -i.right),
            casePin.centerXAnchor.constraint(equalTo: boardHeader.centerXAnchor),
            casePin.centerYAnchor.constraint(equalTo: boardHeader.topAnchor, constant: 1),
            casePin.widthAnchor.constraint(equalToConstant: Self.casePinSide),
            casePin.heightAnchor.constraint(equalToConstant: Self.casePinSide),
        ])
    }

    /// The tag's meta line: what the page's subtitle line used to say. How
    /// the notes sync is the header's chip now (FA-UX-03).
    private var caseMetaText: String {
        let count = visibleNotes.count
        let noun = count == 1 ? "1 note" : "\(count) notes"
        if store.isInFailedLoadState { return "\(noun) \u{00B7} the saved file couldn't be read" }
        if showingArchive { return "\(noun) archived" }
        let archived = store.archivedNotes.count
        let archiveNote = archived == 0 ? "" : " \u{00B7} \(archived) archived"
        return "\(noun)\(archiveNote)"
    }

    /// The pill says something true about the board rather than a permanent
    /// "ACTIVE" sticker: an empty board is genuinely idle, and a board this
    /// app could not read is not a state to dress up (GL-14's rule - an
    /// unreadable file and an empty one must never render the same).
    private var statusText: String {
        if store.isInFailedLoadState { return "UNREADABLE" }
        if showingArchive { return "ARCHIVE" }
        return visibleNotes.isEmpty ? "EMPTY" : "ACTIVE"
    }

    private var statusTint: HelmTint {
        if store.isInFailedLoadState { return .critical }
        if showingArchive { return .neutral }
        return visibleNotes.isEmpty ? .neutral : .good
    }

    // MARK: Notes

    private func rebuildNoteViews() {
        // UX10: the board draws one set or the other, so a note leaving the
        // visible set has its view torn down exactly as a deleted one does.
        let visible = visibleNotes
        let current = Set(visible.map(\.id))
        for (id, noteView) in noteViews where !current.contains(id) {
            noteView.removeFromSuperview()
            noteViews.removeValue(forKey: id)
        }
        for note in visible where noteViews[note.id] == nil {
            addNoteView(for: note)
        }
        for note in visible { noteViews[note.id]?.isArchived = note.isArchived }
        applyColourFilter()
        updateArchiveButton()
        refreshBoardChrome()
        updateOverlay()
    }

    @objc private func archiveToggleTapped() {
        showingArchive.toggle()
        rebuildNoteViews()
        onDrillSubtitleChanged?()
    }

    /// The reviewed mockup prints the archive's size on the button itself
    /// ("Archive 14"), which is the difference between a drawer you know has
    /// something in it and one you have to open to find out. The count is
    /// dropped at zero rather than shown as "Archive 0" - an empty drawer's
    /// honest state is already the button's own quiet default, and a zero
    /// reads as a badge that failed to load.
    ///
    /// `title` is the one HelmButton property a page may set; `restyle()`
    /// owns the other four (AGENTS.md's component index).
    private func updateArchiveButton() {
        let archived = store.archivedNotes.count
        archiveButton.title = showingArchive || archived == 0 ? "Archive" : "Archive \(archived)"
        archiveButton.toolTip = showingArchive
            ? "Back to the board"
            : (archived == 1 ? "Show the 1 archived note" : "Show \(archived) archived notes")
    }

    /// UX10's archive verb, with GL-33's Undo - the caller still holds the
    /// note, so the restore is real rather than a pretend one.
    private func archiveNote(id: String, archived: Bool) {
        guard store.setArchived(id: id, archived: archived) != nil else { return }
        rebuildNoteViews()
        onDrillSubtitleChanged?()
        Toast.showUndo(in: toastHost, message: archived ? "Archived" : "Back on the board") { [weak self] in
            guard let self else { return }
            self.store.setArchived(id: id, archived: !archived)
            self.rebuildNoteViews()
            self.onDrillSubtitleChanged?()
        }
    }

    private func addNoteView(for note: StickyNote) {
        let noteView = StickyNoteView(note: note)
        noteView.onTextChanged = { [weak self, id = note.id] text in
            self?.store.updateText(id: id, text: text)
        }
        noteView.onTitleChanged = { [weak self, id = note.id] title in
            self?.store.updateTitle(id: id, title: title)
        }
        noteView.onMoved = { [weak self, id = note.id] origin in
            self?.store.updatePosition(id: id, x: Double(origin.x), y: Double(origin.y))
        }
        noteView.onEditingEnded = { [weak self] in self?.store.flushPendingWrite() }
        noteView.onResized = { [weak self, id = note.id] size in
            self?.store.updateSize(id: id, width: Double(size.width), height: Double(size.height))
        }
        noteView.onDeleteRequested = { [weak self, id = note.id] in
            self?.deleteNote(id: id)
        }
        noteView.isArchived = note.isArchived
        noteView.onArchiveRequested = { [weak self, id = note.id] in
            self?.archiveNote(id: id, archived: true)
        }
        noteView.onUnarchiveRequested = { [weak self, id = note.id] in
            self?.archiveNote(id: id, archived: false)
        }
        noteView.onMakeTaskRequested = { [weak self, id = note.id] in
            guard let self, let current = self.store.notes.first(where: { $0.id == id }) else { return }
            self.onMakeTaskFromNote?(current)
        }
        // F6: the checklist variant and the colour submenu. Each one writes
        // through the store and then re-applies the result to the note's own
        // view - never `rebuildNoteViews()`, which would tear down the view
        // the captain is typing into and drop the caret with it.
        noteView.onConvertToChecklistRequested = { [weak self, id = note.id] in
            guard let self, let updated = self.store.convertToChecklist(id: id) else { return }
            // The conversion normalises `text` into markdown, so the hidden
            // text view is brought along too - otherwise going straight back
            // to text would show the pre-conversion body.
            self.noteViews[id]?.applyText(updated.text)
            self.noteViews[id]?.applyChecklist(updated.checklist)
        }
        noteView.onConvertToTextRequested = { [weak self, id = note.id] in
            guard let self, let updated = self.store.convertToText(id: id) else { return }
            self.noteViews[id]?.applyText(updated.text)
            self.noteViews[id]?.applyChecklist(updated.checklist)
        }
        noteView.onColorChangeRequested = { [weak self, id = note.id] newColor in
            guard let self, let previous = self.store.updateColor(id: id, color: newColor) else { return }
            self.noteViews[id]?.applyColor(newColor)
            // GL-33: the undo restores the colour the caller already had in
            // hand, rather than guessing at what it used to be.
            Toast.showUndo(in: self.toastHost, message: "Note recoloured") { [weak self] in
                guard let self else { return }
                self.store.updateColor(id: id, color: previous)
                self.noteViews[id]?.applyColor(previous)
            }
        }
        noteView.onChecklistItemToggled = { [weak self, id = note.id] itemID in
            guard let self, let updated = self.store.toggleChecklistItem(noteID: id, itemID: itemID) else { return }
            self.noteViews[id]?.applyChecklist(updated.checklist)
        }
        noteView.onChecklistItemTextChanged = { [weak self, id = note.id] itemID, text in
            // Debounced in the store, like every other keystroke on this
            // page - and deliberately NOT followed by a re-apply, which
            // would rebuild the row under the cursor on every character.
            self?.store.updateChecklistItemText(noteID: id, itemID: itemID, text: text)
        }
        noteView.onChecklistItemRemoved = { [weak self, id = note.id] itemID in
            guard let self, let updated = self.store.removeChecklistItem(noteID: id, itemID: itemID) else { return }
            self.noteViews[id]?.applyChecklist(updated.checklist)
        }
        noteView.onChecklistItemAdded = { [weak self, id = note.id] in
            guard let self, self.store.addChecklistItem(noteID: id) != nil,
                  let updated = self.store.notes.first(where: { $0.id == id }) else { return }
            self.noteViews[id]?.applyChecklist(updated.checklist)
            self.noteViews[id]?.focusLastChecklistRow()
        }
        canvas.addSubview(noteView)
        noteViews[note.id] = noteView
    }

    private func deleteNote(id: String) {
        guard let copy = store.trashCopy(ofNote: id) else { return }
        // FA-UX-06: the note goes to the Trash first. The toast's Undo, ⌘Z
        // and the Trash's Restore all put back the record that was kept
        // (GL-33), and `observeRestores` redraws the board for each.
        let store = self.store
        TrashFlow.moveToTrash(copy, in: toastHost, stores: { .live { $0.sticky = store } }, delete: {
            guard store.deleteNote(id: id) != nil else { return false }
            noteViews[id]?.removeFromSuperview()
            noteViews.removeValue(forKey: id)
            refreshBoardChrome()
            updateOverlay()
            onDrillSubtitleChanged?()
            return true
        }, onRestore: {})
    }

    /// FA-UX-06: a note back from the Trash, however it came back.
    private func showRestoredNotes() {
        guard isViewLoaded else { return }
        rebuildNoteViews()
        refreshBoardChrome()
        updateOverlay()
        onDrillSubtitleChanged?()
    }

    /// The board's header follows the notes on it. (This also set a footer
    /// note count, until UXP-17 left the count to the drill subtitle.)
    private func refreshBoardChrome() {
        applyBoardHeaderTheme()
    }

    private func updateOverlay() {
        let isEmpty = visibleNotes.isEmpty
        let wasShowing = !overlayContainer.isHidden
        overlayContainer.isHidden = !isEmpty
        // R5-UI-05: the frame comes and goes with the cork it frames.
        if wasShowing != isEmpty { applyBoardFrame() }
        guard isEmpty else { return }
        // UX10: an empty *archive* is a different state from an empty board -
        // "click New Note" is wrong advice on a screen where New Note would
        // put the note somewhere the captain is not looking. The empty state
        // is rebuilt when the set changes, since `HelmEmptyState`'s copy is
        // fixed at construction.
        let wantsArchiveCopy = showingArchive
        if overlay != nil && wantsArchiveCopy != overlayIsArchiveCopy {
            overlay?.removeFromSuperview()
            overlay = nil
        }
        overlayIsArchiveCopy = wantsArchiveCopy
        if overlay == nil {
            let state = HelmEmptyState(
                symbol: wantsArchiveCopy ? "archivebox" : "note.text",
                title: wantsArchiveCopy ? "Nothing archived yet" : "Your board is empty",
                body: wantsArchiveCopy
                    ? "Right-click a note (or use its \u{22EF} menu) to archive it, and it waits here instead of crowding the board."
                    : "Click \u{201C}New Note\u{201D} above to add your first sticky note.",
                size: .standard, boxed: false,
                // **UX issue X5.** The board's empty state pointed at a
                // button somewhere else on the page and offered nothing
                // itself. The archive copy keeps none: an empty archive is
                // reached by archiving a note, and seeding one there would
                // be theatre.
                accessory: wantsArchiveCopy ? nil : {
                    let seed = HelmButton(title: "Add an example note", variant: .secondary,
                                          target: self, action: #selector(seedExampleNoteTapped))
                    seed.controlSize = .small
                    seed.toolTip = "Pins one example note you can drag, recolour or delete."
                    return seed
                }(),
                hue: RailDestination.stickyBoard.domainHue,
                artwork: RailDestination.stickyBoard.drillHeaderArtwork)
            state.translatesAutoresizingMaskIntoConstraints = false
            overlayContainer.addSubview(state)
            NSLayoutConstraint.activate([
                state.leadingAnchor.constraint(equalTo: overlayContainer.leadingAnchor),
                state.trailingAnchor.constraint(equalTo: overlayContainer.trailingAnchor),
                state.topAnchor.constraint(equalTo: overlayContainer.topAnchor),
                state.bottomAnchor.constraint(equalTo: overlayContainer.bottomAnchor),
            ])
            overlay = state
        }
        overlay?.applyTheme(theme)
    }

    // MARK: Actions

    /// UX4: the File menu's contextual ⌘N on this page, and `⌘K`'s "New
    /// Sticky Note" verb. Dispatches the board's own toolbar action rather
    /// than duplicating it, so one fix covers every entry point.
    func addNoteFromMenu() { newNoteTapped() }

    @objc private func newNoteTapped() {
        let position = nextPosition()
        let note = store.addNote(
            text: "",
            // Sk-1: a board filtered to one colour adds a note of that
            // colour, or the new note would vanish under the filter.
            color: colourFilter ?? StickyNoteColor.allCases.randomElement() ?? .yellow,
            x: Double(position.x), y: Double(position.y),
            rotationDegrees: Double.random(in: -4...4))
        addNoteView(for: note)
        refreshBoardChrome()
        updateOverlay()
        onDrillSubtitleChanged?()
        // A fresh note is worth naming right away - the reference photo's
        // cards all carry a label, and the title is the field a captain is
        // least likely to discover on their own.
        if let noteView = noteViews[note.id] {
            view.window?.makeFirstResponder(noteView.titleFieldForFocus)
        }
    }

    /// X5: the example note. Everything `newNoteTapped` does, with real
    /// content and without stealing focus into a title field the captain did
    /// not ask to edit.
    @objc private func seedExampleNoteTapped() {
        let position = nextPosition()
        let note = store.addNote(
            title: SeedExamples.stickyTitle,
            text: SeedExamples.stickyText,
            color: StickyNoteColor.allCases.randomElement() ?? .yellow,
            x: Double(position.x), y: Double(position.y),
            rotationDegrees: Double.random(in: -4...4))
        addNoteView(for: note)
        refreshBoardChrome()
        updateOverlay()
        onDrillSubtitleChanged?()
    }

    /// F2: file a captured line as a note, without opening the board first.
    ///
    /// Everything `newNoteTapped` does except the focus - ⌥Space's panel is
    /// what has focus, and stealing it into a board the captain may not even
    /// be looking at would be wrong. The view/footer/overlay refresh is kept,
    /// because a board that is already mounted must not be left showing a
    /// stale count (GL-14's shape: a note that exists and is not drawn reads
    /// as a note that was not captured).
    @discardableResult
    func addCapturedNote(title: String, text: String) -> StickyNote {
        let position = nextPosition()
        let note = store.addNote(
            title: title,
            text: text,
            color: StickyNoteColor.allCases.randomElement() ?? .yellow,
            x: Double(position.x), y: Double(position.y),
            rotationDegrees: Double.random(in: -4...4))
        if isViewLoaded {
            addNoteView(for: note)
            refreshBoardChrome()
            updateOverlay()
        }
        onDrillSubtitleChanged?()
        return note
    }

    /// Reveal one note by id - ⌘K's landing action (audit §6.5b).
    ///
    /// Scrolls it into view and gives it focus. The board is a freeform
    /// canvas, so a note the captain searched for can easily be off-screen;
    /// selecting the destination without moving to the note would be the same
    /// dead end a Recents row for an ended session used to be.
    func revealNote(id: String) {
        // The board only builds note views once its store has loaded, which
        // `viewWillAppear` drives - so a deep link arriving before the page
        // has ever appeared has to build them first.
        rebuildNoteViews()
        guard let noteView = noteViews[id] else { return }
        noteView.scrollToVisible(noteView.bounds.insetBy(dx: -40, dy: -40))
        view.window?.makeFirstResponder(noteView.titleFieldForFocus)
    }

    /// Cascades new notes through a simple grid, wrapping diagonally once a
    /// full grid's worth exist - deterministic and good enough for a
    /// personal quick-notes board; the captain can drag a note anywhere
    /// regardless.
    /// The math itself moved to `StickyBoardMetrics.cascadeOrigin(index:)`
    /// when phase 3's `add_sticky` needed to place a note with no board
    /// mounted - one definition, so a crew-proposed note lands exactly where
    /// this button would have put it.
    private func nextPosition() -> CGPoint {
        // UX10: the *active* count. An archived note is not on the board, so
        // counting it would cascade a new note past a gap that is not there.
        StickyBoardMetrics.cascadeOrigin(index: store.activeNotes.count)
    }

    // MARK: Theme

    /// Sk-1: the cork's own corner radius inside the thin frame.
    static let corkCornerRadius: CGFloat = 12

    private func applyTheme() {
        // **`ThemeManager.swift`'s checklist item 2, and the actual root cause
        // of the captain's "Sticky Board only half re-themes" report.**
        //
        // Layer-backed fills (this page's root, card, canvas) already tracked
        // the theme and were already asserted by the self-test - which is
        // exactly why the bug survived review. What did NOT track it is
        // everything in the subtree that resolves a *system semantic* colour:
        // the scroll view's scroller track and knob, the field editor AppKit
        // lends `titleField`, the note overflow button's `NSMenu`, focus
        // rings. Those resolve against the OS's own light/dark setting, not
        // the in-app theme - so on a Mac in system Dark with a light Helm
        // theme selected, this page rendered dark scrollbars and dark control
        // chrome on a light board, and vice versa. Every other destination in
        // this app has forced this for years (Docs, Review, Hosts, Settings,
        // Updates, Shift, Log Analyzer, Kubernetes, ...); the two newest ones
        // never did.
        view.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)

        view.layer?.backgroundColor = HelmTheme.nsColor(theme.backgroundHex).cgColor
        // The card is the wood picture frame the cork sits inside - its fill
        // shows only as the band `scrollView`'s inset leaves around the
        // board. It is a literal wood tone chosen by light/dark mode, not a
        // theme token, for the same reason the cork is (see
        // `StickyBoardModels.swift`'s header); `applyCardSurface` still owns
        // the radius/shadow so the board keeps the app's own card geometry.
        applyBoardFrame()
        let dark = theme.mode == .dark
        scrollView.backgroundColor = HelmTheme.nsColor(StickyBoardCork.baseHex(dark: dark))
        canvas.applyTheme(theme)
        applyBoardHeaderTheme()
        overlayContainer.wantsLayer = true
        overlayContainer.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        overlay?.applyTheme(theme)
    }

    /// The board card: the wood frame while there is cork to frame, and the
    /// app's plain card while the empty state covers the cork.
    ///
    /// R5-UI-05 (full review #5): the empty state's container is the
    /// chrome-coloured surface and fills the card, but a layer's border draws
    /// above its sublayers, so the frame's darker 1pt edge stayed on top of
    /// it. On Daylight that read as a stray brown keyline round a white card,
    /// where every other page's empty state sits on a plain card. So the
    /// frame is dropped until a note exists, and the empty board is that same
    /// plain card.
    private func applyBoardFrame() {
        HelmCard.applyCardSurface(to: boardCard, theme: theme,
                                  cornerRadius: Self.corkCornerRadius + StickyBoardCork.frameWidth,
                                  daylightRadius: Self.corkCornerRadius + StickyBoardCork.frameWidth)
        guard overlayContainer.isHidden else { return }
        let dark = theme.mode == .dark
        boardCard.layer?.backgroundColor = HelmTheme.nsColor(StickyBoardCork.frameHex(dark: dark)).cgColor
        boardCard.layer?.borderColor = HelmTheme.nsColor(StickyBoardCork.frameHex(dark: dark))
            .blended(withFraction: dark ? 0.25 : 0.18, of: .black)?.cgColor
            ?? boardCard.layer?.borderColor
    }

    #if FM_SELFTESTS
    /// Whether the board card is wearing the wood frame right now.
    var debugBoardShowsFrame: Bool {
        let frame = HelmTheme.nsColor(StickyBoardCork.frameHex(dark: theme.mode == .dark))
        guard let fill = boardCard.layer?.backgroundColor.flatMap(NSColor.init(cgColor:)) else { return false }
        return HelmContrast.components(fill) == HelmContrast.components(frame)
    }
    #endif

    /// The case-file header sits **on the cork**, not on a theme surface, so
    /// its ink is derived from the cork rather than from `chromeInkHex` - the
    /// theme's own ink is chosen against the theme's own background and would
    /// be measurably illegible on tan (a light theme's near-black ink is fine,
    /// a dark theme's near-white ink on light cork is not).
    /// `HelmContrast.legibleOn(fill:preferring:)` is the app's own guaranteed
    /// correction for exactly this "I chose this opaque fill myself" case.
    private func applyBoardHeaderTheme() {
        // Sk-1: the tag is paper, a literal in every theme, so its ink is the
        // paper's own and is measured against the paper, never the cork.
        let paper = HelmTheme.nsColor(Self.casePaperHex)
        let ink = HelmContrast.legibleOn(fill: paper, preferring: HelmTheme.nsColor(Self.caseInkHex))
        boardHeader.layer?.backgroundColor = paper.cgColor
        boardHeader.layer?.shadowColor = NSColor.black.cgColor
        caseKicker.textColor = ink.withAlphaComponent(0.72)
        boardTitle.font = StickyFont.typewriter(HelmType.scaled(Self.caseTitleSize))
        boardTitle.textColor = ink
        caseMeta.stringValue = caseMetaText
        caseMeta.textColor = ink.withAlphaComponent(0.72)
        boardHeader.setAccessibilityLabel("\(boardTitle.stringValue), \(statusText.lowercased()), \(caseMetaText)")

        // The stamp's colour is the state's own, deepened on paper.
        let tint = HelmContrast.legibleOn(fill: paper, preferring: HelmTheme.nsColor(statusTint.hex(in: theme)))
        statusPill.layer?.backgroundColor = NSColor.clear.cgColor
        statusPill.layer?.borderColor = tint.cgColor
        statusDot.layer?.backgroundColor = tint.cgColor
        // `kickerAttributes` is the app's one uppercase/tracked label recipe -
        // hand-rolling `.kern:` anywhere outside `HelmType` is a build failure
        // (`HelmContrastSelfTest.checkNoHandRolledKickers`).
        statusLabel.attributedStringValue = NSAttributedString(
            string: statusText,
            attributes: HelmType.kickerAttributes(color: tint))
        statusLabel.font = .systemFont(ofSize: HelmType.scaled(9.5), weight: .heavy)

        casePin.layer?.backgroundColor = HelmTheme.nsColor("D33A2C").cgColor
        casePin.layer?.borderColor = HelmTheme.nsColor("8F1D14").cgColor
        casePin.layer?.shadowOpacity = 0.35
        casePin.layer?.shadowRadius = 2
        casePin.layer?.shadowOffset = CGSize(width: 0, height: -2)
        floatingBar.applyTheme(theme)
        floatingBar.isHidden = showingArchive || store.isInFailedLoadState || store.activeNotes.isEmpty
        floatingBar.selected = colourFilter
    }


    // MARK: Sk-1 - the colour filter

    /// Shows only `colour`'s notes, or every note for `nil`.
    func setColourFilter(_ colour: StickyNoteColor?) {
        colourFilter = colour
        applyColourFilter()
        floatingBar.selected = colour
    }

    private func applyColourFilter() {
        let notes = Dictionary(visibleNotes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, view) in noteViews {
            view.isHidden = colourFilter.map { notes[id]?.color != $0 } ?? false
            // FA-UX-09: a search dims rather than hides, so the board keeps
            // its shape and a near miss is still where it was.
            let matches = notes[id].map { Self.note($0, matches: searchWords) } ?? true
            view.alphaValue = matches ? 1 : Self.searchDimAlpha
        }
    }

    // MARK: FA-UX-09 - search, Tidy and the board's type

    /// The search field's words. Not persisted, like the colour filter.
    private(set) var searchWords = ""
    static let searchDimAlpha: CGFloat = 0.22

    func setSearch(_ words: String) {
        searchWords = words
        applyColourFilter()
    }

    /// Whether every word appears in the note's title, body or checklist,
    /// ignoring case and accents. Empty words match every note.
    static func note(_ note: StickyNote, matches words: String) -> Bool {
        let needles = words.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !needles.isEmpty else { return true }
        let haystack = ([note.title, note.text] + (note.checklist ?? []).map(\.text)).joined(separator: "\n")
        return needles.allSatisfy { haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Every note on the board onto a grid, grouped by colour, with an Undo
    /// that puts each one back where it was (GL-33).
    func tidy() {
        let notes = store.activeNotes
        guard !notes.isEmpty, !showingArchive else { return }
        let width = scrollView.contentView.bounds.width > 0 ? scrollView.contentView.bounds.width
            : StickyBoardMetrics.canvasSize.width
        let before = Dictionary(notes.map { ($0.id, CGPoint(x: $0.x, y: $0.y)) }, uniquingKeysWith: { a, _ in a })
        let after = StickyBoardMetrics.tidyOrigins(notes, width: width)
        guard after != before else {
            Toast.show(in: toastHost, message: "The board is already tidy")
            return
        }
        place(after)
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        Toast.showUndo(in: toastHost, message: "Tidied \(CountWords.counted(after.count, "note"))") { [weak self] in
            self?.place(before)
        }
    }

    private func place(_ origins: [String: CGPoint]) {
        for (id, origin) in origins {
            store.updatePosition(id: id, x: Double(origin.x), y: Double(origin.y))
            noteViews[id]?.setFrameOrigin(origin)
        }
        store.flushPendingWrite()
    }

    /// The board's face and size, saved on this Mac and applied to every note.
    func setBoardType(_ type: StickyBoardType) {
        type.save()
        floatingBar.type = type
        for view in noteViews.values { view.type = type }
    }

    /// The case tag's name was edited: Return or focus leaving the field
    /// (gotcha (19)). An emptied name goes back to the default.
    func controlTextDidEndEditing(_ obj: Notification) {
        guard (obj.object as? NSTextField) === boardTitle else { return }
        let name = boardTitle.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name == Self.defaultCaseTitle {
            AppDefaults.store.removeObject(forKey: Self.caseTitleKey)
        } else {
            AppDefaults.store.set(name, forKey: Self.caseTitleKey)
        }
        boardTitle.stringValue = Self.savedCaseTitle
        applyBoardHeaderTheme()
    }

    // MARK: Probe / self-test surface

    #if FM_SELFTESTS
    var debugStore: StickyBoardStore { store }
    var debugCanvas: StickyBoardCanvasView { canvas }
    var debugBoardCard: NSView { boardCard }
    /// How far down the (flipped) canvas the floating board header reaches -
    /// review #3's B12 measures the cascade's first row against this rather
    /// than against `headerClearance`, so the constant cannot drift away from
    /// the header it was measured from.
    var debugBoardHeaderBottomInset: CGFloat {
        boardHeader.convert(boardHeader.bounds, to: scrollView).maxY
    }
    var debugNoteViews: [String: StickyNoteView] { noteViews }
    var debugOverlayVisible: Bool { !overlayContainer.isHidden }
    /// UXP-17: every label drawn on the page outside the board's cards, so a
    /// suite can assert the note count is not repeated there.
    var debugPageLabels: [String] {
        view.subviews.compactMap { ($0 as? NSTextField)?.stringValue }
    }
    var debugBoardHeader: NSView { boardHeader }
    var debugBoardTitle: NSTextField { boardTitle }
    var debugCaseMeta: String { caseMeta.stringValue }
    var debugFloatingBar: StickyBoardFloatingBar { floatingBar }
    /// Ends an edit of the board's name the way focus leaving it does.
    func debugCommitCaseTitle(_ name: String) {
        boardTitle.stringValue = name
        controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: boardTitle))
    }
    var debugStatusLabel: NSTextField { statusLabel }
    var debugStatusDot: NSView { statusDot }
    var debugScrollView: NSScrollView { scrollView }
    func debugNewNote() { newNoteTapped() }
    /// A suite that wrote notes straight into the store brings the board up to date.
    func debugReloadNotes() { rebuildNoteViews() }
    /// X5: the real button's action, so a check drives what a click drives.
    func debugSeedExampleNote() { seedExampleNoteTapped() }
    func debugDeleteNote(id: String) { deleteNote(id: id) }
    /// Drives the real toolbar action, so a suite exercises the archive
    /// drawer the way the button does rather than setting the flag itself.
    func debugToggleArchive() { archiveToggleTapped() }
    /// Review bug B13: whether this page's store is actually git-backed, so a
    /// suite can assert the subtitle's claim against the truth rather than
    /// against a literal.
    var debugStoreHasGitSync: Bool { store.gitSync != nil }
    var debugShowingArchive: Bool { showingArchive }
    var debugArchiveButton: HelmButton { archiveButton }
    /// Re-themes this instance directly, bypassing `ThemeManager.shared.
    /// setTheme` - which persists to real `UserDefaults` - so a self-test
    /// theme sweep never clobbers the captain's own saved preference on a
    /// shared dev machine (`UnifiedSearch.swift`'s own `debugApplyTheme`
    /// establishes this exact pattern).
    func debugApplyTheme(_ theme: HelmTheme) {
        self.theme = theme
        applyTheme()
    }
    #endif
}

// R2-UX-04: New Note is the page's primary verb, the far-right filled button
// in the sidebar layout; Archive stays an outlined page action.
extension StickyBoardController: WorkspacePrimaryActionProviding {
    var workspacePrimaryAction: NSView? { newNoteButton }
}

/// Sk-1: the case tag's meta line says what the grey subtitle line said - the
/// counts and the sync state - so the sidebar layout's header line draws
/// nothing on this page and gives up its slot. The subtitle stays the page's
/// summary for the floating bar and the crew panel.
extension StickyBoardController: WorkspaceHeaderLineCollapsing {
    var collapsesEmptyHeaderLine: Bool { true }
    var drawsSubtitleOnHeaderLine: Bool { false }
}

// FA-UX-03: the notes' sync, as the header's one chip shows it.
//
// **Review bug B13.** This page once hard-coded "synced to manjesh-config"
// into its subtitle, so it made that claim under an `FM_STICKY_BOARD_DIR` or
// `FM_SHIFT_DIR` override, where the store has no `gitSync` at all, and kept
// making it while a push was failing. The chip's state is derived from the
// store instead, through the same mapping every page uses.
extension StickyBoardController: WorkspaceSyncStatusProviding {
    var workspaceSyncInput: SyncChipInput { store.gitSync == nil ? .notSetUp : syncStatus.chipInput }
}
