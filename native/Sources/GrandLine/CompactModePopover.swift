// Grand Line - native macOS app.
//
// F22's compact popover: the whole app in 330pt, as the reviewed mockup draws
// it - a header, four tabs, a capture line and a footer.
//
// **The header is MB-1's hero head** (Helm 10.4.0, the captain's pick from the
// hero restyle board in `data/grandline-hero-restyle-designs-scout/`). It was
// a plain "Grand Line · compact mode" title over the tab strip. It is now a
// `PopoverHeroHeader` in the `.verdict` style on the quiet-ink palette, as the
// notifications panel's N-1 head is, and its words follow the tab that is
// showing (`CompactHeroWords`): "2 of 6 done today" with a ring and the
// streak, "3 notes on the board", "3 codes ready", "Ask the crew". The tab
// strip moved into the head as the same `HelmSegmentedTabs` in the hero's ink
// (`heroInk`), so ← →, the radio roles and the selection are unchanged. The
// Today pane leaves its own header out in this host only, because the head
// says the same three things. Locked, the head says so with a padlock and
// the tabs leave it, and the pane keeps the same password check.
//
// **The four tabs are the app's existing menu-bar popovers, merged.** That is
// the mockup's own judgment call, quoted in `CompactMode.swift`'s header, and
// it is what this file is mostly about:
//
//   * **Vault** is `PoneglyphMenuBarPopoverController`, the same controller
//     F16's own status item owns, hosted here at this popover's width with
//     its header suppressed. Not a reimplementation - the countdown rings,
//     the copy flash, the vault-locked state and the per-second ticking are
//     that file's, and its `stopTicking()` is still honoured on close.
//   * **Crew** is `StrawHatMenuBarPopoverController`, the same way. Its ask
//     field, its four-state reply area and its "Open Straw Hat Pirates" are
//     unchanged.
//   * **Today** and **Notes** are new panes, and the Notes one is the third
//     popover the report says did not exist. Today is the Tasks popover in
//     the Bridge shape the captain approved (`TasksBridgeView.swift`): the
//     same `TasksBridgePane` the Tasks menu-bar item shows, so the two doors
//     to the captain's day are one surface rather than two lookalikes.
//
// Everything either pane displays is derived by `CompactModeDigest` from an
// injected clock, so nothing here computes a date or reads `Date()`.
//
// **It owns no store.** Every number arrives through a closure and every
// write leaves through one, wired by `AppDelegate` to the same shared stores
// the main window's pages use (GL-23).

import AppKit

// MARK: - The tabs

/// The popover's four tabs, in the mockup's own order.
enum CompactModeTab: String, CaseIterable {
    case today
    case notes
    case vault
    case crew

    var title: String {
        switch self {
        case .today: return "Today"
        case .notes: return "Notes"
        case .vault: return "Vault"
        case .crew: return "Crew"
        }
    }

    /// Where the footer's capture line files what is typed while this tab is
    /// showing, or `nil` when the tab has no capture of its own.
    ///
    /// Two of the four do. Crew already owns a field - its own ask line,
    /// inside its pane - and a second field under it asking the same question
    /// differently is worse than no field. The vault deliberately has none:
    /// `PoneglyphMenuBarController`'s header is explicit that a menu-bar
    /// surface with no window and no Touch ID gate is the wrong place to hand
    /// out credential material, and that argument runs in both directions -
    /// it is also the wrong place to *type* one.
    var captureDestination: CaptureDestination? {
        switch self {
        case .today: return .task
        case .notes: return .sticky
        case .vault, .crew: return nil
        }
    }

    /// The placeholder over the capture line, which names what pressing
    /// return will actually do rather than saying "Capture something…" on a
    /// tab that files a task and on one that files a sticky note.
    var capturePlaceholder: String {
        switch self {
        case .today: return "Capture a task, press \u{23CE}\u{2026}"
        case .notes: return "Capture a note, press \u{23CE}\u{2026}"
        case .vault, .crew: return ""
        }
    }
}

// MARK: - The popover's content

final class CompactModePopoverController: NSViewController {

    /// The mockup's own 330pt. Wide enough for a task title plus its caption
    /// at `HelmType`'s row sizes, and the width both embedded panes are built
    /// at so nothing inside letterboxes.
    ///
    /// Measured against the mockup rather than read off its pixels: the
    /// mockup image is rendered at ~1.76x (its "Grand Line" title measures
    /// 115px against the real app's 65.5pt at the same 12.5pt semibold), so
    /// its 540px-wide card is ~307pt, not the ~520pt a raw pixel read
    /// suggests. 330 is the mockup's card, slightly generous.
    static let width: CGFloat = 330

    /// **The popover is one fixed size, on every tab.**
    ///
    /// It used to report `view.fittingSize.height` per tab, so the card grew
    /// and shrank as the captain moved between Today / Notes / Vault / Crew -
    /// measured on the captain's own screenshots at 286 / 246 / 211 / 279pt,
    /// four different shapes for one surface. A popover is chrome, not a
    /// document: its footer and its tab strip have to stay where the hand
    /// left them.
    ///
    /// It was 360, the F22 mockup's own proportion at this width. The Today
    /// tab's Bridge shape (the captain's approved Tasks popover) moved it to
    /// 520: measured in the tour lab, 360 left room for the Now card alone,
    /// with Up next and the backlog entirely below the fold, which defeats a
    /// layout whose point is "now, then next" at one glance. 520 shows the
    /// Now card and three Up next rows on Dusk and Daylight at the default
    /// text size. It is still one size on every tab, and a tab whose content
    /// is taller than the region scrolls inside it - `bodyScroll` - rather
    /// than growing the card.
    static let height: CGFloat = 520

    // MARK: Wiring (all of it supplied by `AppDelegate`)

    /// The due tasks as the flat rows the right-click status menu lists, and
    /// the overdue count behind the badge.
    var todayProvider: (() -> CompactTodayDigest)?
    /// The Today tab itself, in the Bridge shape (`TasksBridge.digest`).
    var bridgeProvider: (() -> TasksBridgeDigest)?
    /// The Notes tab's rows.
    var notesProvider: (() -> [CompactNoteRow])?
    /// The Vault tab's rows, and whether the vault itself is unlocked.
    ///
    /// Held here rather than on `vaultPane`: that controller is the *content*
    /// F16's status item renders, and the providers belong to whoever is
    /// presenting it - `PoneglyphMenuBarController` for the standalone item,
    /// this popover for the tab. Both point at the same
    /// `AppShellController.poneglyphQuickCodes`, so there is still exactly one
    /// `CredentialVaultStore` (GL-23).
    var vaultCodesProvider: (() -> [PoneglyphQuickCode])?
    var vaultUnlockedProvider: (() -> Bool)?
    /// Complete or un-complete one task from its checkbox.
    var onSetTaskCompleted: ((String, Bool) -> Void)?
    /// Claim a backlog task: set it to the existing In progress status.
    var onClaimTask: ((String) -> Void)?
    /// Mark one follow-up done from its Up next row.
    var onSetFollowUpDone: ((String) -> Void)?
    /// Start the focus timer on a task. Nil hides the Now card's Start focus.
    var onStartFocus: ((String) -> Void)? {
        didSet {
            todayPane.onStartFocus = onStartFocus == nil ? nil : { [weak self] id in
                self?.onStartFocus?(id)
                self?.renderPane()
            }
        }
    }
    /// Open the full window on one task or one follow-up.
    var onOpenTask: ((String) -> Void)?
    var onOpenFollowUp: ((String) -> Void)?
    /// Open the full window on Tasks, with nothing selected.
    var onOpenTasks: (() -> Void)?
    /// Open the full window on the Sticky Board, revealing one note.
    var onRevealNote: ((String) -> Void)?
    /// Open the full window on the Sticky Board.
    var onOpenStickyBoard: (() -> Void)?
    /// Vegapunk, Phase 6: Waiting on you for the Crew tab's section, or nil
    /// for no section at all (the desk hidden from the sidebar, or the app
    /// locked on `.vegapunkMenuBar`).
    var waitingGlanceProvider: (() -> VegapunkReach.Glance?)?
    /// Vegapunk, Phase 6: the section starts or stops being on screen: the
    /// popover is open, unlocked, on the Crew tab. `AppDelegate` wires this
    /// to the shell's one source, as its `.popover` viewer.
    var onWaitingSectionSeen: ((Bool) -> Void)?
    /// Open the full window on Vegapunk with one row picked, or on the page.
    var onOpenWaitingRow: ((String) -> Void)?
    var onOpenVegapunk: (() -> Void)?
    /// The footer's capture line. The same `CaptureFiler` ⌥Space uses, so a
    /// task typed here and a task typed there are one code path
    /// (`AppShellController.makeCaptureFiler`).
    var captureFiler: CaptureFiler = .unwired

    /// MB-1: every note on the Sticky Board that is not archived, for the
    /// Notes head ("12 notes on the board"). The rows stop at
    /// `CompactModeDigest.maxRows`, so their count is not the board's. Nil
    /// means the count is not known, and the head says so (GL-14).
    var noteCountProvider: (() -> Int)?

    var onOpenFullWindow: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    /// Close the popover - used by a pane that has just navigated the window.
    var onDismiss: (() -> Void)?
    /// `(typed password, completion(success))` - the lock pane's own escape
    /// hatch (GL-09). `AppDelegate` wires this to
    /// `AppShellController.attemptUnlockFromCompactMode`, the exact password
    /// check and unlock transition the real lock screen's own `onAttempt`
    /// runs, so a wrong guess here and a wrong guess there are one check
    /// rather than two.
    var onAttemptUnlock: ((String, @escaping (Bool) -> Void) -> Void)?
    /// The Google half of the same escape hatch (`fm/grandline-google-signin-lock`),
    /// used instead of `onAttemptUnlock` while the lock asks Google:
    /// `LockPresenter.signInFromCompactMode`, the lock screen's own sign-in.
    var onSignIn: ((@escaping (LockPresenter.CompactSignInStep) -> Void) -> Void)?
    /// Cancels the sign-in `onSignIn` started.
    var onCancelSignIn: (() -> Void)?
    /// Forwarded to `popover.contentSize`.
    ///
    /// It reports `Self.contentSize` - the same two numbers every time,
    /// whichever tab is showing. It used to report the active tab's own
    /// fitting height, which is what made the card change shape under the
    /// captain's hand. Kept as a callback rather than set once at
    /// construction because `NSPopover` needs telling, and a surface that
    /// stops reporting its size at all is the harder thing to notice.
    var onSizeChanged: ((NSSize) -> Void)?

    // MARK: Chrome

    /// MB-1's headline size. The `.verdict` style's own 21pt is a page hero's.
    /// Beside the ring and the gear the Today words have 168pt, and at 21pt
    /// "2 of 6 done today" measures 177pt in the rounded heavy face, so it
    /// truncated. 15pt is the board's own, and measures 130pt.
    static let headlineSize: CGFloat = 15
    /// The Today ring: the board's 44pt, the size Tasks' own band ring is.
    static let ringSide: CGFloat = 44
    /// The ring's track on the gradient, as the notifications head draws it.
    static let ringTrackAlpha: CGFloat = 0.26

    private let settingsButton = HelmButton(title: "", variant: .quiet, size: .small, symbol: "gearshape")
    private let ring = HelmRingGauge(side: CompactModePopoverController.ringSide)
    private let tabs = HelmSegmentedTabs(
        items: CompactModeTab.allCases.map { .init(id: $0.rawValue, title: $0.title) },
        selected: CompactModeTab.today.rawValue,
        size: .compact,
        // The mockup draws four equal full-width segments, and this popover
        // pins both of the control's edges - which without `equalWidths` is
        // gotcha (10) exactly. See that parameter's own note.
        equalWidths: true)
    /// The hero head: a glass tile, the tab's words, the ring and the gear on
    /// the title row, and the tab strip as its body.
    private lazy var head = PopoverHeroHeader(
        symbol: CompactHeroWords.appSymbol, tileStyle: .glass, tileSide: 32,
        insets: NSEdgeInsets(top: HelmMetrics.s3, left: 14, bottom: HelmMetrics.s3, right: 14),
        body: tabs, bodySpacing: HelmMetrics.s3, titleStyle: .verdict,
        quietInk: HelmHeroColumn.quietInkAlpha, titleSize: Self.headlineSize)
    /// What the head says right now.
    private(set) var heroWords: CompactHeroWords?

    private let bodyContainer = NSStackView()

    private let captureField = HelmTextField(placeholder: CompactModeTab.today.capturePlaceholder)
    private let captureButton = HelmButton(title: "\u{23CE}", variant: .primary, size: .small)
    private let captureRow = NSStackView()
    private let captureNotice = NSTextField(labelWithString: "")

    private let hotkeyHint = HelmKeyHint(
        keys: HelmKeyHint.keys(for: [.control, .option], key: "G"), caption: "toggle")
    private let openWindowButton = HelmButton(title: "Open full window", variant: .quiet, size: .small)

    private let captureDivider = NSView()
    private let footerDivider = NSView()

    // MARK: Panes

    private let todayPane = CompactTodayPane()
    private let notesPane = CompactNotesPane()
    /// Exposed so `AppDelegate` can wire them to the same shell methods the
    /// standalone status items use - see this file's header for why these are
    /// the real controllers rather than lookalikes.
    let vaultPane = PoneglyphMenuBarPopoverController(width: CompactModePopoverController.width,
                                                      showsOwnHeader: false)
    let crewPane = StrawHatMenuBarPopoverController(width: CompactModePopoverController.width,
                                                    showsOwnHeader: false)
    /// GL-09's escape hatch: shown in place of the other four whenever
    /// `isLocked`, so the popover has something real to open into instead of
    /// refusing outright (`CompactMode.swift`'s `prepareContentToShow()`).
    private let lockPane = CompactLockPane()
    /// Vegapunk, Phase 6: Waiting on you, cut short, above the crew pane.
    let waitingSection = VegapunkGlanceView()
    /// Between `prepareToShow` (or its locked twin) and `popoverDidClose`.
    private var isPresented = false

    private var selected: CompactModeTab = .today
    private var theme: HelmTheme = ThemeManager.shared.theme
    /// Whether the popover is currently showing `lockPane` instead of the
    /// four tabs. Deliberately separate from `AppLockGate.shared.isLocked`:
    /// this is "what is this view showing right now", decided once when the
    /// popover opens (`prepareToShowLocked()`/`prepareToShow()`), not a live
    /// mirror of the gate - the gate can change under a popover that is
    /// already open (a session-expiry lock firing mid-use), and that case is
    /// handled by `CompactModeController`'s own `AppLockGate.shared.observe`
    /// closing the popover outright, not by this view re-deciding itself.
    private var isLocked = false

    // MARK: Build

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.height))
        root.wantsLayer = true
        view = root

        // Hosted as real child view controllers, not loose views: both panes
        // are `NSViewController`s with their own lifecycle, and the vault's
        // ticker is torn down from `viewDidDisappear`-adjacent code paths
        // that only fire for a controller AppKit actually knows about.
        addChild(vaultPane)
        addChild(crewPane)

        buildHeader()
        buildBody()
        buildCaptureRow()
        buildFooter()

        // **Three pieces, not one column, and that is the whole fix.**
        //
        // The chrome above the body and the chrome below it are each pinned
        // to their own edge of a fixed-size root; the body is whatever is
        // left between them. So the head, the tab strip in it, the capture
        // line and the footer are at the same coordinates on all four tabs,
        // and a tab whose content wants more room gets a scroller rather than
        // dragging the popover's own frame with it.
        //
        // Doing this with one stack instead would mean handing the body the
        // stack's slack, and neither `bodyContainer` (an `NSStackView`) nor a
        // scroll view has an intrinsic size - so a hugging priority on either
        // is a no-op, which is AGENTS.md gotcha (12) exactly.
        bottomGroup.setViews([captureDivider, captureRow, captureNotice,
                              footerDivider, footerRow], in: .leading)
        bottomGroup.orientation = .vertical
        bottomGroup.alignment = .leading
        // The dividers carry the vertical rhythm, so the stack's own spacing
        // is the gap either side of one - half of `s2`, which is what makes a
        // divider read as a rule between two groups rather than as a third
        // element with its own margins.
        bottomGroup.spacing = HelmMetrics.s1
        bottomGroup.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(bottomGroup)
        for child in bottomGroup.arrangedSubviews {
            child.widthAnchor.constraint(equalTo: bottomGroup.widthAnchor).isActive = true
        }
        root.addSubview(head)

        buildBodyScroll()
        root.addSubview(bodyScroll)

        NSLayoutConstraint.activate([
            // Both fixed, both required: this view *is* the popover's content
            // size, and `renderPane` reports exactly these two numbers rather
            // than measuring anything.
            root.widthAnchor.constraint(equalToConstant: Self.width),
            root.heightAnchor.constraint(equalToConstant: Self.height),

            // The head runs edge to edge from the top, as the board draws it:
            // the gradient is the popover's top, not a card inside it.
            head.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            head.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            head.topAnchor.constraint(equalTo: root.topAnchor),

            bottomGroup.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bottomGroup.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bottomGroup.bottomAnchor.constraint(equalTo: root.bottomAnchor,
                                                constant: -HelmMetrics.s2),

            bodyScroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bodyScroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            // No rule under the head: the gradient's edge is the boundary. The
            // panes carry their own 8pt top inset, so the content starts 10pt
            // under the head, the board's `.pbody` padding.
            bodyScroll.topAnchor.constraint(equalTo: head.bottomAnchor,
                                            constant: HelmMetrics.s0),
            bodyScroll.bottomAnchor.constraint(equalTo: bottomGroup.topAnchor,
                                               constant: -HelmMetrics.s1),
        ])

        tabs.onSelect = { [weak self] id in
            guard let tab = CompactModeTab(rawValue: id) else { return }
            self?.select(tab)
        }

        applyTheme(ThemeManager.shared.theme)
        renderPane()
    }

    private let footerRow = NSStackView()

    /// The chrome pinned to the bottom edge. The head is pinned to the top
    /// one. See `loadView` for why these are two pieces rather than one stack.
    private let bottomGroup = NSStackView()

    /// The fixed region every tab's content is laid out *within*.
    ///
    /// Overflow is the case this exists for: the Today tab caps at
    /// `CompactModeDigest.maxRows` tasks, and five rows plus both chips is
    /// taller than the region at the smaller text sizes GL-32 scales up to.
    /// Before this, that case grew the popover; now it scrolls.
    private let bodyScroll = NSScrollView()

    private func buildBodyScroll() {
        bodyScroll.translatesAutoresizingMaskIntoConstraints = false
        bodyScroll.drawsBackground = false
        bodyScroll.borderType = .noBorder
        bodyScroll.hasVerticalScroller = true
        bodyScroll.hasHorizontalScroller = false
        bodyScroll.autohidesScrollers = true
        // Pinned rather than inherited. With "Show scroll bars: Always" a
        // legacy scroller reserves a real ~15pt track that narrows the clip
        // view - and both embedded panes constrain their own root to
        // `Self.width` at required priority, so a narrowed clip view is a
        // constraint conflict rather than a cosmetic inset. An overlay
        // scroller reserves nothing.
        bodyScroll.scrollerStyle = .overlay
        bodyScroll.verticalScrollElasticity = .allowed

        // Flipped, per gotcha (9): a plain `NSView` document view puts y=0 at
        // its *bottom*, so content shorter than the viewport - which is every
        // tab here, most of the time - would rest against the bottom of the
        // clip view with a blank gap above it.
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(bodyContainer)
        bodyScroll.documentView = document

        NSLayoutConstraint.activate([
            // The *clip* view, never the scroll view - gotcha (4).
            document.widthAnchor.constraint(equalTo: bodyScroll.contentView.widthAnchor),
            bodyContainer.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            bodyContainer.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            bodyContainer.topAnchor.constraint(equalTo: document.topAnchor),
            bodyContainer.bottomAnchor.constraint(equalTo: document.bottomAnchor),
        ])
    }

    /// Put the body back at the top on every tab switch.
    ///
    /// `SettingsController`'s own `scrollToTop()` pair, for the same reason:
    /// a flipped document view keeps the scroll offset it had, so arriving on
    /// a short tab after scrolling a long one would land mid-content.
    private func scrollBodyToTop() {
        bodyScroll.contentView.scroll(to: .zero)
        bodyScroll.reflectScrolledClipView(bodyScroll.contentView)
    }

    /// MB-1's head: the ring and the gear in its trailing slot, the tab strip
    /// as its body. The head's own row is gotcha (10)'s `.fill`, with only
    /// the words free to give way, so the ring and the gear never shrink.
    private func buildHeader() {
        settingsButton.target = self
        settingsButton.action = #selector(settingsTapped)
        settingsButton.toolTip = "Compact mode settings"
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        ring.translatesAutoresizingMaskIntoConstraints = false
        ring.isHidden = true
        for fixed in [ring, settingsButton] as [NSView] {
            fixed.setContentHuggingPriority(.required, for: .horizontal)
            fixed.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        head.trailing.addArrangedSubview(ring)
        head.trailing.addArrangedSubview(settingsButton)

        for divider in [captureDivider, footerDivider] {
            divider.wantsLayer = true
            divider.translatesAutoresizingMaskIntoConstraints = false
            divider.heightAnchor.constraint(equalToConstant: 1).isActive = true
        }
    }

    private func buildBody() {
        // The tab strip is the head's body, so the head insets it and spans
        // it across the popover (`equalWidths` holds the four segments equal).
        tabs.translatesAutoresizingMaskIntoConstraints = false

        bodyContainer.orientation = .vertical
        bodyContainer.alignment = .leading
        bodyContainer.spacing = 0
        bodyContainer.translatesAutoresizingMaskIntoConstraints = false

        // All four panes are arranged subviews from the start, and exactly one
        // is unhidden. A hidden arranged subview of an `NSStackView` drops out
        // of layout entirely - gotcha (11)'s one named exception - so only the
        // showing tab contributes any height, with no constraint swapping,
        // which is what `StrawHatMenuBarPopoverController` already does for
        // its own four states.
        //
        // What that height no longer decides is the popover's own. This stack
        // is the document view of `bodyScroll`, which occupies a fixed region
        // between the top and bottom chrome - so a taller tab scrolls inside
        // the card instead of resizing it.
        todayPane.onOpenTasks = { [weak self] in
            self?.onOpenTasks?()
            self?.onDismiss?()
        }
        todayPane.onSetTaskCompleted = { [weak self] id, done in
            self?.onSetTaskCompleted?(id, done)
            // Re-derive rather than mutate the row in place: the store is the
            // truth, and completing a task can change what the *other* rows
            // say (the next task becomes Now, a capped list gains a row).
            self?.renderPane()
        }
        todayPane.onClaimTask = { [weak self] id in
            self?.onClaimTask?(id)
            self?.renderPane()
        }
        todayPane.onSetFollowUpDone = { [weak self] id in
            self?.onSetFollowUpDone?(id)
            self?.renderPane()
        }
        todayPane.onOpenTask = { [weak self] id in
            self?.onOpenTask?(id)
            self?.onDismiss?()
        }
        todayPane.onOpenFollowUp = { [weak self] id in
            self?.onOpenFollowUp?(id)
            self?.onDismiss?()
        }
        notesPane.onRevealNote = { [weak self] id in
            self?.onRevealNote?(id)
            self?.onDismiss?()
        }
        notesPane.onOpenBoard = { [weak self] in
            self?.onOpenStickyBoard?()
            self?.onDismiss?()
        }
        lockPane.onAttempt = { [weak self] password, completion in
            guard let self, let onAttemptUnlock = self.onAttemptUnlock else {
                completion(false)
                return
            }
            onAttemptUnlock(password) { [weak self] success in
                if success {
                    // Same-thread, same call stack as the completion - the
                    // password check itself completes on the main queue
                    // (`AppShellController.attemptUnlockFromCompactMode`), so
                    // there is no race between showing the real tabs here and
                    // the caller re-enabling its own field/button on failure.
                    self?.transitionToUnlockedContent()
                }
                completion(success)
            }
        }

        lockPane.onSignIn = { [weak self] update in
            guard let self, let onSignIn = self.onSignIn else {
                update(.failed("Grand Line couldn\u{2019}t start Google sign-in from here. Open the full window."))
                return
            }
            onSignIn(update)
        }
        lockPane.onCancelSignIn = { [weak self] in self?.onCancelSignIn?() }
        // The presenter has already opened the gate when this fires, so the
        // tabs the popover builds pass their own gate.
        lockPane.onSignedIn = { [weak self] in self?.transitionToUnlockedContent() }
        waitingSection.onOpenRow = { [weak self] id in
            self?.onOpenWaitingRow?(id)
            self?.onDismiss?()
        }
        waitingSection.onOpenDesk = { [weak self] in
            self?.onOpenVegapunk?()
            self?.onDismiss?()
        }
        waitingSection.isHidden = true
        for pane in [todayPane, notesPane, vaultPane.view, waitingSection, crewPane.view, lockPane] as [NSView] {
            pane.translatesAutoresizingMaskIntoConstraints = false
            bodyContainer.addArrangedSubview(pane)
            pane.widthAnchor.constraint(equalTo: bodyContainer.widthAnchor).isActive = true
        }
    }

    private func buildCaptureRow() {
        captureField.target = self
        captureField.action = #selector(captureSubmitted)
        captureField.translatesAutoresizingMaskIntoConstraints = false
        // MB-1 draws the capture line as a raised well (the board's `.rfield`),
        // the card's own colour with a hairline, rather than a sunken one.
        captureField.wellSurface = .raised
        captureButton.target = self
        captureButton.action = #selector(captureSubmitted)
        captureButton.toolTip = "File this where the active tab keeps things"
        captureButton.translatesAutoresizingMaskIntoConstraints = false

        captureRow.setViews([captureField, captureButton], in: .leading)
        captureRow.orientation = .horizontal
        captureRow.alignment = .centerY
        captureRow.distribution = .fill
        captureRow.spacing = HelmMetrics.s2
        captureRow.translatesAutoresizingMaskIntoConstraints = false
        captureRow.edgeInsets = NSEdgeInsets(top: HelmMetrics.s1, left: HelmMetrics.s4,
                                             bottom: HelmMetrics.s1, right: HelmMetrics.s3)
        // The field is the one thing that flexes; the button is a fixed
        // control. Gotcha (5) again.
        captureButton.setContentHuggingPriority(.required, for: .horizontal)
        captureButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        captureField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // A capture that is refused has to say so - `CaptureFilingOutcome`
        // carries the reason precisely so nothing swallows it, and the panel
        // ⌥Space draws keeps the typed text on screen with the message. This
        // is the same posture in one line.
        captureNotice.font = HelmType.captionSmall()
        captureNotice.lineBreakMode = .byTruncatingTail
        captureNotice.translatesAutoresizingMaskIntoConstraints = false
        captureNotice.isHidden = true
    }

    private func buildFooter() {
        hotkeyHint.translatesAutoresizingMaskIntoConstraints = false
        openWindowButton.target = self
        openWindowButton.action = #selector(openWindowTapped)
        openWindowButton.toolTip = "Leave compact mode and bring the window back"
        openWindowButton.translatesAutoresizingMaskIntoConstraints = false

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        let collapsed = spacer.widthAnchor.constraint(equalToConstant: 0)
        collapsed.priority = .defaultLow
        collapsed.isActive = true

        // The hint has no intrinsic size, so without a hug of its own the
        // row's slack landed inside it, and its own stack then set "toggle"
        // about 70pt away from ⌃ ⌥ G (gotchas (10) and (12), measured in
        // MB-1's renders). `columnHug` beats the spacer's 250 and never a
        // label's compression resistance, so the hint is exactly its keys
        // and its caption.
        let hintHug = hotkeyHint.widthAnchor.constraint(equalToConstant: 0)
        hintHug.priority = HelmDaylightPriority.columnHug
        hintHug.isActive = true

        footerRow.setViews([hotkeyHint, spacer, openWindowButton], in: .leading)
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.distribution = .fill
        footerRow.spacing = HelmMetrics.s2
        footerRow.translatesAutoresizingMaskIntoConstraints = false
        footerRow.edgeInsets = NSEdgeInsets(top: 0, left: HelmMetrics.s4, bottom: 0, right: HelmMetrics.s3)
    }

    // MARK: Presentation

    /// One open: re-read everything and re-measure.
    ///
    /// Called by `CompactModeController.prepareToShow()`, never on a timer -
    /// the vault pane's own per-second tick is its business and is started by
    /// its `present(codes:vaultUnlocked:)` below.
    func prepareToShow() {
        _ = view   // force `loadView()`; `loadViewIfNeeded()` is macOS 14+
        isLocked = false
        isPresented = true
        settingsButton.isHidden = false
        captureField.stringValue = ""
        hideCaptureNotice()
        renderPane()
        focusCaptureField()
    }

    /// GL-09's escape hatch: called instead of `prepareToShow()` whenever
    /// `AppLockGate` refuses (`CompactMode.swift`'s `prepareContentToShow()`).
    ///
    /// Shows `lockPane` and nothing else - the tab strip, the capture line
    /// and the four tabs' own content are all hidden, and none of their
    /// providers is ever called, so no captain data is touched before the
    /// password check below actually succeeds. `transitionToUnlockedContent()`
    /// is what `lockPane`'s own `onAttempt` reaches on success.
    func prepareToShowLocked() {
        _ = view
        isLocked = true
        isPresented = true
        lockPane.reset()
        renderLockState()
        lockPane.focusPrimaryControl()
    }

    /// `lockPane`'s own `onAttempt` success path: leave the locked state and
    /// build the real content, exactly as if the popover had opened unlocked
    /// in the first place.
    private func transitionToUnlockedContent() {
        prepareToShow()
    }

    /// Shows only `lockPane` - the tab strip, the capture line and every
    /// data-bearing pane hidden, per `prepareToShowLocked()`'s own header.
    private func renderLockState() {
        _ = view
        head.setBodyHidden(true)
        showHeroWords(lockPane.isGoogle ? .lockedGoogle : .locked)
        settingsButton.isHidden = true
        todayPane.isHidden = true
        notesPane.isHidden = true
        vaultPane.view.isHidden = true
        crewPane.view.isHidden = true
        waitingSection.isHidden = true
        onWaitingSectionSeen?(false)
        captureRow.isHidden = true
        captureDivider.isHidden = true
        lockPane.isHidden = false

        view.layoutSubtreeIfNeeded()
        scrollBodyToTop()
        onSizeChanged?(Self.contentSize)
    }

    /// The popover closed. Forwarded to the vault pane so its 1Hz ticker
    /// stops - GL-13 applied to a timer nobody can see, and the same call
    /// `PoneglyphMenuBarController.popoverDidClose` makes.
    func popoverDidClose() {
        vaultPane.stopTicking()
        isPresented = false
        onWaitingSectionSeen?(false)
    }

    /// Vegapunk, Phase 6: the shell's source read the fleet. The section is
    /// drawn again only while it is on screen; the next open draws it anyway.
    func waitingReadingChanged() {
        guard isPresented, !isLocked, selected == .crew else { return }
        renderWaitingSection()
    }

    /// Waiting on you, or nothing: the provider says whether there is a
    /// section at all, and a Mac with no firstmate home has none.
    private func renderWaitingSection() {
        guard !isLocked, selected == .crew, let glance = waitingGlanceProvider?(), glance.state != .noHome else {
            waitingSection.isHidden = true
            return
        }
        waitingSection.render(glance, theme: theme)
        waitingSection.isHidden = false
    }

    func select(_ tab: CompactModeTab) {
        guard tab != selected else { return }
        selected = tab
        tabs.select(tab.rawValue)
        hideCaptureNotice()
        captureField.stringValue = ""
        renderPane()
        focusCaptureField()
    }

    /// Build whichever tab is showing, hide the other three, and report the
    /// new height.
    ///
    /// Guarded on `isLocked` defensively - every caller already only runs from
    /// a control that `renderLockState()` hid, so this should be unreachable
    /// while locked, but a provider read is exactly what GL-09 exists to keep
    /// from ever firing on a stale wire-up.
    private func renderPane() {
        guard !isLocked else { return }
        _ = view
        // Each tab's head is read from the same values its pane renders, so
        // the two can never disagree. A provider that was never wired is an
        // unknown count, never a zero (GL-14).
        let words: CompactHeroWords
        switch selected {
        case .today:
            let digest = bridgeProvider?()
            todayPane.present(digest ?? .empty, theme: theme)
            words = .today(digest, overdue: todayProvider?().overdueCount)
        case .notes:
            let rows = notesProvider?() ?? []
            notesPane.present(rows, theme: theme)
            words = .notes(onBoard: noteCountProvider?(), shown: rows.count)
        case .vault:
            // The real controller's real entry point. `AppDelegate` wires its
            // providers to the one `CredentialVaultController`.
            let codes = vaultCodesProvider?()
            let unlocked = vaultUnlockedProvider?() ?? false
            vaultPane.present(codes: codes ?? [], vaultUnlocked: unlocked)
            words = .vault(codes: codes?.count, unlocked: unlocked)
        case .crew:
            // The crew pane holds its own conversation state across opens.
            words = .crew
        }
        // Vegapunk, Phase 6: the section above the crew pane asks the desk to
        // read first, so a first read already says "Reading" when drawn.
        onWaitingSectionSeen?(isPresented && selected == .crew)
        renderWaitingSection()

        head.setBodyHidden(false)
        showHeroWords(words)
        todayPane.isHidden = selected != .today
        notesPane.isHidden = selected != .notes
        vaultPane.view.isHidden = selected != .vault
        crewPane.view.isHidden = selected != .crew
        lockPane.isHidden = true

        let hasCapture = selected.captureDestination != nil
        captureRow.isHidden = !hasCapture
        captureDivider.isHidden = !hasCapture
        if hasCapture { captureField.placeholderString = selected.capturePlaceholder }

        view.layoutSubtreeIfNeeded()
        scrollBodyToTop()
        onSizeChanged?(Self.contentSize)
    }

    /// The head's words, its glyph and the Today ring.
    private func showHeroWords(_ words: CompactHeroWords) {
        heroWords = words
        head.setSymbol(words.symbol)
        head.set(kicker: words.kicker, title: words.headline, subtitle: words.detail)
        ring.isHidden = words.ring == nil
        if let progress = words.ring {
            ring.configure(fraction: progress.fraction, text: progress.text)
            ring.setSpokenLabel(progress.spoken)
        }
    }

    /// What the popover is, on every tab. Never measured from the content -
    /// see `height`.
    static var contentSize: NSSize { NSSize(width: width, height: height) }

    private func focusCaptureField() {
        guard selected.captureDestination != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.captureRow.isHidden else { return }
            self.view.window?.makeFirstResponder(self.captureField)
        }
    }

    // MARK: Actions

    @objc private func captureSubmitted() {
        guard let destination = selected.captureDestination else { return }
        let typed = captureField.stringValue
        let draft = CaptureRouter.draft(from: typed)
        guard !draft.isEmpty else { return }
        switch captureFiler.file(destination, draft) {
        case .filed, .handedOff:
            captureField.stringValue = ""
            hideCaptureNotice()
            // The tab the capture landed on is the tab showing, so the new
            // row appears without the captain having to reopen anything.
            renderPane()
        case .refused(let why):
            // The typed text stays in the field. Losing a capture to a
            // failure is the one outcome ⌥Space's own panel refuses to allow,
            // and this is the same rule.
            showCaptureNotice(why)
        }
    }

    private func showCaptureNotice(_ text: String) {
        captureNotice.stringValue = text
        captureNotice.isHidden = false
        captureNotice.textColor = HelmContrast.legibleTintedText(
            tintHex: HelmTint.critical.hex(in: theme),
            overAnyOf: [HelmTheme.nsColor(theme.chromeBackgroundHex)],
            theme: theme)
        view.layoutSubtreeIfNeeded()
        // The notice lives in the bottom group, so showing it takes its room
        // out of the body region rather than out of the popover's frame - but
        // the size is still reported, because `NSPopover` re-reads it and a
        // caller that stops hearing about layout changes is one refactor away
        // from a stale frame.
        onSizeChanged?(Self.contentSize)
    }

    private func hideCaptureNotice() {
        guard !captureNotice.isHidden else { return }
        captureNotice.isHidden = true
        captureNotice.stringValue = ""
    }

    @objc private func settingsTapped() { onOpenSettings?() }
    @objc private func openWindowTapped() { onOpenFullWindow?() }

    // MARK: Theme

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        _ = view
        // `ThemeManager.swift`'s checklist item 2. The popover's own
        // appearance is forced by `CompactModeController`; this is the
        // content's half - without the explicit `appearance` on this view
        // every system-semantic colour inside it (the field editor AppKit
        // lends `captureField`, the focus ring, an `NSMenu`) would resolve
        // against the OS rather than the Helm theme.
        view.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
        view.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor

        let hairline = HelmTheme.nsColor(theme.chromeLineHex).withAlphaComponent(HelmCard.dividerAlpha)
        for divider in [captureDivider, footerDivider] {
            divider.layer?.backgroundColor = hairline.cgColor
        }
        // The head first: the tabs, the gear and the ring read its ink.
        head.applyTheme(theme)
        tabs.applyTheme(theme)
        paintHeroControls()
        hotkeyHint.applyTheme(theme)
        todayPane.applyTheme(theme)
        notesPane.applyTheme(theme)
        vaultPane.applyTheme(theme)
        crewPane.applyTheme(theme)
        waitingSection.applyTheme(theme)
        lockPane.applyTheme(theme)
        if !captureNotice.isHidden { showCaptureNotice(captureNotice.stringValue) }
        // `settingsButton`, `captureButton` and `openWindowButton` are
        // `HelmButton`s and theme themselves - a page must never set their
        // font, title attributes, tint or bezel (the component index's own
        // rule, source-guarded).
    }

    /// The tabs, the gear and the ring in the head's ink, read after its
    /// theme pass. The chosen tab is solid ink with its words in the head's
    /// deeper stop, as the notifications head's chosen list is.
    private func paintHeroControls() {
        let ink = head.ink
        tabs.heroInk = ink
        tabs.heroSelection = head.deepStop
        settingsButton.heroInk = ink
        ring.trackColorOverride = ink.withAlphaComponent(Self.ringTrackAlpha)
        ring.valueColorOverride = ink
        ring.labelColorOverride = ink
        ring.applyTheme(theme, hue: .blue)
    }

    #if FM_SELFTESTS
    var debugSelectedTab: CompactModeTab { selected }
    var debugTabs: HelmSegmentedTabs { tabs }
    var debugTodayPane: CompactTodayPane { todayPane }
    var debugNotesPane: CompactNotesPane { notesPane }
    var debugCaptureRowIsHidden: Bool { captureRow.isHidden }
    var debugBodyScroll: NSScrollView { bodyScroll }
    /// The chrome's own frames, so a suite can assert they do not move
    /// between tabs rather than only that the outer frame matches.
    var debugChromeFrames: [String: NSRect] {
        // In the root's own coordinates: each of these sits inside a group
        // stack, so a raw `.frame` would compare two different spaces.
        func inRoot(_ v: NSView) -> NSRect { v.convert(v.bounds, to: view) }
        return ["tabs": inRoot(tabs), "footer": inRoot(footerRow),
                "header": inRoot(head), "body": inRoot(bodyScroll)]
    }
    var debugHead: PopoverHeroHeader { head }
    var debugRing: HelmRingGauge { ring }
    var debugCaptureNotice: String? { captureNotice.isHidden ? nil : captureNotice.stringValue }
    var debugCaptureField: HelmTextField { captureField }
    var debugOpenWindowButton: HelmButton { openWindowButton }
    var debugHotkeyHint: HelmKeyHint { hotkeyHint }
    var debugSettingsButton: HelmButton { settingsButton }
    var debugVisiblePaneCount: Int {
        [todayPane.isHidden, notesPane.isHidden, vaultPane.view.isHidden, crewPane.view.isHidden]
            .filter { !$0 }.count
    }
    func debugSubmitCapture() { captureSubmitted() }
    func debugRenderPane() { renderPane() }
    /// Whether the popover is currently showing `lockPane` instead of the
    /// four tabs - the regression coverage for the compact-mode lock
    /// deadlock's content half (`CompactMode.swift`'s own `debugPrepareContentToShow()`
    /// covers the controller's decision half).
    var debugIsLocked: Bool { isLocked }
    var debugLockPane: CompactLockPane { lockPane }
    /// Whether the tab strip is out of the head (it is the head's body).
    var debugTabsRowIsHidden: Bool { head.debugBodyIsHidden }
    #endif
}

// MARK: - The Today pane

/// The Today tab, in the Bridge shape the captain approved for the Tasks
/// popover: the shared `TasksBridgePane` (Today and the date, done today and
/// the streak, the Now card, Up next and the backlog), then the footer's
/// Open Tasks.
///
/// It used to be a flat list of due tasks with a checkbox each. Everything
/// that list did is still here: the due tasks are the Now card and Up next,
/// each with a visible check, overdue still reads red and says "Overdue" in
/// words, and the focus and follow-up chips sit under the list as before.
final class CompactTodayPane: NSView {
    var onSetTaskCompleted: ((String, Bool) -> Void)?
    var onOpenTasks: (() -> Void)?
    var onClaimTask: ((String) -> Void)?
    var onOpenTask: ((String) -> Void)?
    var onSetFollowUpDone: ((String) -> Void)?
    var onOpenFollowUp: ((String) -> Void)?
    /// Nil hides the Now card's Start focus.
    var onStartFocus: ((String) -> Void)? {
        didSet {
            bridge.onStartFocus = onStartFocus == nil ? nil : { [weak self] id in self?.onStartFocus?(id) }
        }
    }

    /// MB-1: no header of its own here. The popover's hero head says the
    /// date, done today and the streak.
    private let bridge = TasksBridgePane(showsPin: false, showsHeader: false)
    private let footer = TasksBridgeFooter(showsSettings: false)
    private var theme: HelmTheme = ThemeManager.shared.theme

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false

        bridge.onCheckOffTask = { [weak self] id in self?.onSetTaskCompleted?(id, true) }
        bridge.onClaimTask = { [weak self] id in self?.onClaimTask?(id) }
        bridge.onOpenTask = { [weak self] id in self?.onOpenTask?(id) }
        bridge.onCompleteFollowUp = { [weak self] id in self?.onSetFollowUpDone?(id) }
        bridge.onOpenFollowUp = { [weak self] id in self?.onOpenFollowUp?(id) }
        footer.onOpenTasks = { [weak self] in self?.onOpenTasks?() }

        addSubview(bridge)
        addSubview(footer)
        NSLayoutConstraint.activate([
            bridge.leadingAnchor.constraint(equalTo: leadingAnchor),
            bridge.trailingAnchor.constraint(equalTo: trailingAnchor),
            bridge.topAnchor.constraint(equalTo: topAnchor),
            footer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: HelmMetrics.s3),
            footer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -HelmMetrics.s3),
            footer.topAnchor.constraint(equalTo: bridge.bottomAnchor, constant: HelmMetrics.s1),
            footer.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -HelmMetrics.s2),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func present(_ digest: TasksBridgeDigest, theme: HelmTheme) {
        self.theme = theme
        bridge.present(digest, theme: theme)
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        bridge.applyTheme(theme)
    }

    #if FM_SELFTESTS
    var debugBridge: TasksBridgePane { bridge }
    var debugFooter: TasksBridgeFooter { footer }
    var debugRowTitles: [String] { bridge.debugTimelineRows.map { $0.debugTitle } }
    var debugChipsAreHidden: Bool { bridge.debugChipsAreHidden }
    var debugChipTexts: [String] { bridge.debugChipTexts }
    #endif
}

// MARK: - The Notes pane

/// The third popover the report says did not exist: the Sticky Board's newest
/// notes, each opening the board on that note.
///
/// Built to `PoneglyphMenuBarPopoverController`'s shape rather than to a new
/// one - a rows stack, a loud empty state, and one persistent "Open …"
/// affordance at the bottom - because that is the convention the two existing
/// menu-bar surfaces already established and the spec's own instruction was
/// to follow it rather than invent a third style.
final class CompactNotesPane: NSView {
    var onRevealNote: ((String) -> Void)?
    var onOpenBoard: (() -> Void)?

    private let rowsStack = NSStackView()
    private let emptyState = HelmEmptyState(
        symbol: "note.text",
        body: "The Sticky Board is empty. Capture a note below and it lands on the board.",
        size: .compact)
    private let openBoardButton = HelmButton(title: "Open Sticky Board \u{2192}", variant: .quiet, size: .small)
    private let column = NSStackView()

    private var rows: [CompactNoteRowView] = []
    private lazy var rowRows = HelmKeyedRows(stack: rowsStack)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false

        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 2
        rowsStack.translatesAutoresizingMaskIntoConstraints = false

        emptyState.translatesAutoresizingMaskIntoConstraints = false
        openBoardButton.target = self
        openBoardButton.action = #selector(openBoardTapped)
        openBoardButton.translatesAutoresizingMaskIntoConstraints = false

        column.setViews([rowsStack, emptyState, openBoardButton], in: .leading)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s2
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: HelmMetrics.s3),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -HelmMetrics.s3),
            column.topAnchor.constraint(equalTo: topAnchor, constant: HelmMetrics.s2),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -HelmMetrics.s2),
        ])
        for child in column.arrangedSubviews {
            child.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func present(_ notes: [CompactNoteRow], theme: HelmTheme) {
        autoreleasepool {
            // P2: keyed by note id, the same as the Today tab's rows.
            rowRows.reconcile(notes, key: \.id, make: { model in
                let row = CompactNoteRowView(model: model)
                let id = model.id
                row.onClick = { [weak self] in self?.onRevealNote?(id) }
                return row
            }, update: { view, model in
                (view as? CompactNoteRowView)?.configure(model)
            })
            rows = rowRows.orderedRows.compactMap { $0 as? CompactNoteRowView }
        }
        rowsStack.isHidden = notes.isEmpty
        emptyState.isHidden = !notes.isEmpty
        applyTheme(theme)
    }

    func applyTheme(_ theme: HelmTheme) {
        emptyState.applyTheme(theme)
        for row in rows { row.applyTheme(theme) }
    }

    @objc private func openBoardTapped() { onOpenBoard?() }

    #if FM_SELFTESTS
    var debugRowTitles: [String] { rows.map { $0.debugTitle } }
    var debugRowDetails: [String] { rows.map { $0.debugDetail } }
    var debugEmptyStateIsHidden: Bool { emptyState.isHidden }
    var debugRows: [CompactNoteRowView] { rows }
    #endif
}

// MARK: - The lock pane

/// GL-09's escape hatch for a locked app in compact mode: shown in place of
/// the four tabs, never alongside them.
///
/// Before this pane existed, a locked app's popover simply refused to open at
/// all (`CompactMode.swift`'s old `iconClicked()`) - and since every launch
/// locks immediately, a captain who had compact mode already enabled from a
/// previous session had no window, no lock screen and no popover: nothing but
/// a beep. This is deliberately not a second copy of `LockScreenController`'s
/// boat-and-wave scene - there is no room for one at 330pt - but the
/// verification itself is not re-derived: `onAttempt` is wired straight to
/// `AppShellController.attemptUnlockFromCompactMode`, the same
/// `VaultSource.verifyAppPassword` check and the same `hideLock()`/
/// `onUnlocked?()` unlock transition the real lock screen's own `onAttempt`
/// runs.
///
/// MB-1: "Grand Line is locked" and "Enter your password to unlock." are the
/// popover's hero head now (`CompactHeroWords.locked`), so the pane is the
/// field, Unlock and the error line.
///
/// **Google sign-in** (`fm/grandline-google-signin-lock`). While the lock asks
/// Google (`GoogleSignInSetup.usesGoogle`), the pane shows Continue with
/// Google, a waiting line with Cancel, and the error line instead - and no
/// password field, so nothing here can submit the Automic Vault password in
/// that mode. `LockPresenter.attemptUnlockFromCompactMode` refuses it as well,
/// so the field's absence is not the only guard. The mode is read every time
/// the pane is about to show.
final class CompactLockPane: NSView {
    /// MB-1: the form is a centred column at most this wide, as the board
    /// draws it, rather than running the popover's full width.
    static let columnWidth: CGFloat = 240

    /// `(typed password, completion(success))`, mirroring
    /// `LockScreenController.onAttempt` exactly so both call sites read the
    /// same shape.
    var onAttempt: ((String, @escaping (Bool) -> Void) -> Void)?

    private let passwordField = HelmSecureTextField(placeholder: "\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}\u{2022}")
    /// H4's un-clipped host for the field's focus glow - `LockScreenController`'s
    /// own `passwordWell`, same reason.
    private let passwordWell = NSView()
    private let unlockButton = HelmButton(title: "Unlock", variant: .primary, size: .small)
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    private let column = NSStackView()

    /// Whether the lock asks Google. A seam so a suite drives both modes.
    var usesGoogle: () -> Bool = { GoogleSignInSetup.usesGoogle }
    /// The mode the pane last showed.
    private(set) var isGoogle = false
    /// Starts one Google sign-in; `update` reports each step, on main.
    var onSignIn: ((@escaping (LockPresenter.CompactSignInStep) -> Void) -> Void)?
    /// Cancels the sign-in in flight.
    var onCancelSignIn: (() -> Void)?
    /// The pinned account signed in. The popover shows its real tabs.
    var onSignedIn: (() -> Void)?
    private let googleButton = GoogleSignInButton()
    private let waitingLabel = NSTextField(labelWithString: "Waiting for your browser\u{2026}")
    private let cancelButton = HelmButton(title: "Cancel", variant: .quiet, size: .small)
    private let waitingRow = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false

        googleButton.target = self
        googleButton.action = #selector(signInTapped)
        waitingLabel.font = HelmType.caption()
        waitingLabel.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.target = self
        cancelButton.action = #selector(cancelSignInTapped)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        waitingRow.setViews([waitingLabel, cancelButton], in: .leading)
        waitingRow.orientation = .horizontal
        waitingRow.spacing = HelmMetrics.s2
        waitingRow.translatesAutoresizingMaskIntoConstraints = false

        passwordField.target = self
        // The board's raised well, as the capture line's is.
        passwordField.wellSurface = .raised
        passwordField.action = #selector(submitTapped)
        passwordWell.translatesAutoresizingMaskIntoConstraints = false
        passwordWell.addSubview(passwordField)
        NSLayoutConstraint.activate([
            passwordField.leadingAnchor.constraint(equalTo: passwordWell.leadingAnchor),
            passwordField.trailingAnchor.constraint(equalTo: passwordWell.trailingAnchor),
            passwordField.topAnchor.constraint(equalTo: passwordWell.topAnchor),
            passwordField.bottomAnchor.constraint(equalTo: passwordWell.bottomAnchor),
        ])
        passwordField.glowHost = passwordWell

        unlockButton.target = self
        unlockButton.action = #selector(submitTapped)
        unlockButton.keyEquivalent = "\r"
        unlockButton.translatesAutoresizingMaskIntoConstraints = false

        errorLabel.font = HelmType.captionSmall()
        errorLabel.alignment = .center
        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.isHidden = true

        column.setViews([passwordWell, unlockButton, googleButton, waitingRow, errorLabel], in: .leading)
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = HelmMetrics.s2
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        // Centred and capped, with inequalities rather than a required width
        // tie (gotcha (3)), and the preference to fill below 500 (gotcha (13)).
        let fills = column.widthAnchor.constraint(equalTo: widthAnchor, constant: -2 * HelmMetrics.s3)
        fills.priority = HelmDaylightPriority.contentTie
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: HelmMetrics.s3),
            column.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -HelmMetrics.s3),
            column.centerXAnchor.constraint(equalTo: centerXAnchor),
            column.widthAnchor.constraint(lessThanOrEqualToConstant: Self.columnWidth),
            fills,
            column.topAnchor.constraint(equalTo: topAnchor, constant: HelmMetrics.s4),
            column.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -HelmMetrics.s2),
        ])
        // The field spans the column. Unlock keeps its own width, centred
        // under it, as the board's small button is. The error line is left
        // untied, as before: it starts hidden, and the stack detaches a
        // hidden view, which would drop a width tie to it on the first
        // layout pass. Its one sentence is centred by the column.
        passwordWidth = passwordWell.widthAnchor.constraint(equalTo: column.widthAnchor)
        passwordWidth?.isActive = true
    }

    /// The field's width tie. The stack detaches a hidden view, which drops
    /// this tie, so the Google mode's hiding of the field would leave it
    /// untied on the way back. `showGoogleResting` re-asserts it.
    private var passwordWidth: NSLayoutConstraint?

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// Called every time the pane is about to show - clears whatever a
    /// previous attempt (in this session or an earlier one) left behind, and
    /// shows the controls for the lock's current mode.
    func reset() {
        passwordField.stringValue = ""
        passwordField.isEnabled = true
        unlockButton.isEnabled = true
        errorLabel.isHidden = true
        isGoogle = usesGoogle()
        showGoogleResting(error: nil)
    }

    func focusPasswordField() {
        window?.makeFirstResponder(passwordField)
    }

    /// The password field in the password mode; Google's button in the other.
    func focusPrimaryControl() {
        if !isGoogle { focusPasswordField(); return }
        window?.makeFirstResponder(googleButton.isHidden ? cancelButton : googleButton)
    }

    /// Shows the mode's resting controls: the password form, or Continue
    /// with Google. Exactly one set is in the column.
    private func showGoogleResting(error: String?) {
        passwordWell.isHidden = isGoogle
        if !isGoogle, passwordWell.superview === column, passwordWidth?.isActive == false {
            passwordWidth?.isActive = true
        }
        unlockButton.isHidden = isGoogle
        // Return is Unlock's only in the password mode.
        if isGoogle {
            unlockButton.keyEquivalent = ""
        } else {
            unlockButton.keyEquivalent = "\r"
        }
        googleButton.isHidden = !isGoogle
        googleButton.isEnabled = true
        waitingRow.isHidden = true
        guard isGoogle else { return }
        errorLabel.stringValue = error ?? ""
        errorLabel.isHidden = error == nil
    }

    @objc private func signInTapped() {
        guard isGoogle, let onSignIn else { return }
        onSignIn { [weak self] step in
            guard let self else { return }
            switch step {
            case .waiting:
                self.googleButton.isHidden = true
                self.waitingRow.isHidden = false
                self.errorLabel.isHidden = true
            case .failed(let line):
                self.showGoogleResting(error: line)
                self.focusPrimaryControl()
            case .cancelled:
                self.showGoogleResting(error: nil)
                self.focusPrimaryControl()
            case .unlocked:
                self.showGoogleResting(error: nil)
                self.onSignedIn?()
            }
        }
    }

    @objc private func cancelSignInTapped() {
        onCancelSignIn?()
    }

    @objc private func submitTapped() {
        let typed = passwordField.stringValue
        // Google sign-in on: there is no password to submit from here.
        guard !isGoogle, !typed.isEmpty, let onAttempt else { return }
        errorLabel.isHidden = true
        passwordField.isEnabled = false
        unlockButton.isEnabled = false
        onAttempt(typed) { [weak self] success in
            guard let self else { return }
            if !success {
                self.passwordField.isEnabled = true
                self.unlockButton.isEnabled = true
                self.passwordField.stringValue = ""
                self.errorLabel.stringValue = "That password didn't match. Try again."
                self.errorLabel.isHidden = false
                self.window?.makeFirstResponder(self.passwordField)
            }
            // On success there is nothing further to do here:
            // `CompactModePopoverController.lockPane.onAttempt` hears the same
            // completion and transitions the whole popover to its unlocked
            // content - this pane does not decide that for itself.
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        passwordField.domainHue = .blue
        passwordField.applyTheme(theme)
        unlockButton.domainHue = .blue
        cancelButton.domainHue = .blue
        // FA-UI-11: the menu-bar lock is the lock screen's hero, as that is.
        unlockButton.fillsWithDomainHue = true
        waitingLabel.textColor = HelmTheme.mutedInk(theme)
        errorLabel.textColor = HelmContrast.legibleTintedText(
            tintHex: HelmTint.critical.hex(in: theme),
            overAnyOf: [HelmTheme.nsColor(theme.chromeBackgroundHex)],
            theme: theme)
    }

    #if FM_SELFTESTS
    var debugPasswordField: HelmSecureTextField { passwordField }
    var debugColumn: NSStackView { column }
    var debugErrorLabel: NSTextField { errorLabel }
    var debugUnlockButton: HelmButton { unlockButton }
    var debugErrorLabelText: String? { errorLabel.isHidden ? nil : errorLabel.stringValue }
    var debugGoogleButton: GoogleSignInButton { googleButton }
    var debugWaitingRow: NSStackView { waitingRow }
    var debugCancelSignInButton: HelmButton { cancelButton }
    var debugPasswordWellIsHidden: Bool { passwordWell.isHidden }
    /// Drives the real buttons, through their own target and action.
    func debugClickSignIn() { googleButton.performClick(nil) }
    func debugClickCancelSignIn() { cancelButton.performClick(nil) }
    /// Drives the real submit path - `submitTapped` itself, not a copy -
    /// without needing a real first-responder/keyDown round trip, matching
    /// `CompactModePopoverController.debugSubmitCapture()`'s own shape.
    func debugSubmit(_ password: String) {
        passwordField.stringValue = password
        submitTapped()
    }
    #endif
}

// MARK: - Rows

/// One sticky-note row: the note's own paper colour as a swatch, its title
/// and its detail.
final class CompactNoteRowView: HoverHighlightView {
    var onClick: (() -> Void)?

    private let swatch = NSView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private var model: CompactNoteRow

    init(model: CompactNoteRow) {
        self.model = model
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        cornerRadius = HelmMetrics.rChip + 1
        accessibilityRoleOverride = .button
        onAccessibilityPress = { [weak self] in self?.onClick?() }
        addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(clicked)))

        swatch.wantsLayer = true
        swatch.translatesAutoresizingMaskIntoConstraints = false
        swatch.layer?.cornerRadius = 3

        titleLabel.font = .systemFont(ofSize: HelmType.scaled(12.5), weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        detailLabel.font = HelmType.captionSmall()
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.translatesAutoresizingMaskIntoConstraints = false

        let text = NSStackView(views: [titleLabel, detailLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        text.translatesAutoresizingMaskIntoConstraints = false

        addSubview(swatch)
        addSubview(text)
        NSLayoutConstraint.activate([
            swatch.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            swatch.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            swatch.widthAnchor.constraint(equalToConstant: 12),
            swatch.heightAnchor.constraint(equalToConstant: 12),
            text.leadingAnchor.constraint(equalTo: swatch.trailingAnchor, constant: HelmMetrics.s2),
            text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            text.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            text.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
        swatch.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        configure(model)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// The row's content from its model, for a new row and a kept one (P2)
    /// alike.
    func configure(_ model: CompactNoteRow) {
        self.model = model
        // The note's own paper colour, so the row carries the same identity
        // the board does - a literal hex the captain chose, which no
        // `HelmTint` case honestly describes (the distinction
        // `IconTileView.literalHex` already draws).
        swatch.layer?.backgroundColor = HelmTheme.nsColor(model.color.paperHex).cgColor
        titleLabel.stringValue = model.title
        detailLabel.stringValue = model.detail
        detailLabel.isHidden = model.detail.isEmpty
        accessibilityLabelOverride = "\(model.title) - \(model.detail)"
    }

    @objc private func clicked() { onClick?() }

    func applyTheme(_ theme: HelmTheme) {
        normalColor = .clear
        hoverColor = HelmTheme.nsColor(theme.chromeInkHex).withAlphaComponent(0.06)
        titleLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        detailLabel.textColor = HelmTheme.mutedInk(theme)
    }

    #if FM_SELFTESTS
    var debugTitle: String { titleLabel.stringValue }
    var debugDetail: String { detailLabel.stringValue }
    var debugSwatchColor: NSColor {
        guard let cg = swatch.layer?.backgroundColor else { return .clear }
        return NSColor(cgColor: cg) ?? .clear
    }
    func debugClick() { clicked() }
    #endif
}

// MARK: - The chip

/// A small, non-interactive "symbol + text" chip, for the Today tab's focus
/// and follow-up counts.
///
/// A local view rather than a reach for a shared component, and worth saying
/// why: this app has no shared chip. The two closest things are
/// `HelmCountBadge` (a bare number in a card header's action slot, no symbol,
/// no text) and `CaptureChip`/`ReadingListCardView.chip`, which are both
/// *clickable* and private to their own surfaces. Promoting one of those into
/// a shared component is a design-system change and does not belong in a
/// feature branch - so this stays deliberately small and local, and the
/// component index is not being contradicted.
final class CompactChip: NSView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var symbolName: String = "clock"

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = HelmMetrics.rChip

        icon.translatesAutoresizingMaskIntoConstraints = false
        label.font = HelmType.captionSmall()
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        addSubview(label)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 10),
            icon.heightAnchor.constraint(equalToConstant: 10),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            topAnchor.constraint(equalTo: label.topAnchor, constant: -3),
            bottomAnchor.constraint(equalTo: label.bottomAnchor, constant: 3),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func configure(symbol: String, text: String) {
        symbolName = symbol
        label.stringValue = text
    }

    /// `tint: nil` is the no-identity chip: `HelmField.fill` plus ink, never
    /// a `HelmTint.neutral` wash - see `CompactTodayPane.applyTheme`.
    func applyTheme(_ theme: HelmTheme, tint: HelmTint?) {
        let fill: NSColor
        let foreground: NSColor
        if let tint {
            let resolved = HelmContrast.tintedSurface(tintHex: tint.hex(in: theme),
                                                      theme: theme,
                                                      target: HelmContrast.textTarget)
            fill = resolved.fill
            foreground = resolved.foreground
        } else {
            fill = HelmField.fill(theme)
            foreground = HelmTheme.mutedInk(theme)
        }
        layer?.backgroundColor = fill.cgColor
        label.textColor = foreground
        icon.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold))
        icon.contentTintColor = foreground
    }

    #if FM_SELFTESTS
    var debugText: String { label.stringValue }
    var debugTextColor: NSColor { label.textColor ?? .clear }
    var debugFillColor: NSColor {
        guard let cg = layer?.backgroundColor else { return .clear }
        return NSColor(cgColor: cg) ?? .clear
    }
    #endif
}
