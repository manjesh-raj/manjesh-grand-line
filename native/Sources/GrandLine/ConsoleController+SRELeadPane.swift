// Grand Line - native macOS app.
//
// The SRE Lead pane's width, its divider and rail, and the keyboard path
// between it and the terminal (`fm/grandline-sre-lead-redesign`, phase 1).
//
// **Width.** The pane sits beside the terminal, so every point it takes is a
// point the terminal gives up. It opens at the width the captain last dragged
// it to (`fm.sreLead.paneWidth`, 380pt until they do), within 300-640pt, and
// never leaves the terminal less than `sreLeadMinTerminalWidth`. The width is
// computed here rather than solved by constraints because the chat inside the
// pane wraps its labels at a width it is told (gotcha (22)), so something has
// to know the number anyway.
//
// **Rail.** Collapsing folds the pane to a narrow card. The session keeps
// running and the thread stays as it was, so expanding is instant. Whether a
// page's pane is collapsed is kept in memory only: a relaunch opens SRE Lead
// at full width.
//
// **Keyboard.** ⌘J moves the keyboard between the terminal and the SRE Lead
// composer, opening or expanding the pane on the way. Esc in the composer goes
// back to the terminal. After an answer the keyboard returns to the composer,
// but only when it was already in the pane: an answer landing while the
// captain types in the terminal never takes the keyboard from them.

import AppKit

extension ConsoleController {

    // MARK: Width

    /// Under the window's own 500 (gotcha (13)), so the pane gives way to the
    /// window rather than ever resizing it.
    static let sreLeadPaneWidthPriority = NSLayoutConstraint.Priority(490)
    static let sreLeadPaneDefaultWidth: CGFloat = 380
    static let sreLeadPaneMinWidth: CGFloat = 300
    static let sreLeadPaneMaxWidth: CGFloat = 640
    /// What the terminal keeps when the window is narrow: about 50 columns at
    /// the default font, enough to read a `kubectl get pods` line.
    static let sreLeadMinTerminalWidth: CGFloat = 420
    static let sreLeadPaneWidthKey = "fm.sreLead.paneWidth"
    /// A collapsed pane: the rail plus the workspace margin past it.
    static var sreLeadRailPaneWidth: CGFloat { SRELeadPaneRail.width + HelmMetrics.s3 }

    /// The pane's width for a proposed one on a page `pageWidth` wide.
    ///
    /// The terminal's floor gives way to the pane's own minimum on a page too
    /// narrow for both, so the pane is always usable.
    static func clampedSRELeadPaneWidth(_ proposed: CGFloat, pageWidth: CGFloat) -> CGFloat {
        var upper = sreLeadPaneMaxWidth
        if pageWidth > 0 { upper = min(upper, pageWidth - sreLeadMinTerminalWidth) }
        return max(sreLeadPaneMinWidth, min(proposed, upper)).rounded()
    }

    /// The width the captain last dragged the pane to, or the default.
    var sreLeadSavedPaneWidth: CGFloat {
        let saved = CGFloat(AppDefaults.store.double(forKey: Self.sreLeadPaneWidthKey))
        guard saved > 0 else { return Self.sreLeadPaneDefaultWidth }
        return min(max(saved, Self.sreLeadPaneMinWidth), Self.sreLeadPaneMaxWidth)
    }

    /// The expanded pane's width on this page as it is now.
    var sreLeadExpandedPaneWidth: CGFloat {
        Self.clampedSRELeadPaneWidth(sreLeadDragWidth ?? sreLeadSavedPaneWidth, pageWidth: view.bounds.width)
    }

    /// The SRE Lead card's width when the pane is expanded.
    var sreLeadExpandedCardWidth: CGFloat { sreLeadExpandedPaneWidth - HelmMetrics.s3 }

    /// What the pane's width constraint should hold right now.
    var sreLeadPaneTargetWidth: CGFloat {
        guard sreLeadPaneIsOpen else { return 0 }
        return sreLeadPaneCollapsed ? Self.sreLeadRailPaneWidth : sreLeadExpandedPaneWidth
    }

    /// Puts the pane, the card, the rail and the divider where the recorded
    /// state says they go, and tells every chat its width. `deferChatRewrap`
    /// is for a stream of changes (a drag, a live resize), which re-wrap the
    /// thread once the stream rests.
    func applySRELeadPaneGeometry(deferChatRewrap: Bool = false) {
        let open = sreLeadPaneIsOpen
        let collapsed = open && sreLeadPaneCollapsed
        sreLeadFittedPageWidth = view.bounds.width
        sreLeadPaneWidthConstraint.constant = sreLeadPaneTargetWidth
        // The card keeps its expanded width while the pane is closed or
        // folded, and the pane clips it. The chat inside therefore never
        // lays out at a width nobody will see.
        let cardWidth = sreLeadExpandedCardWidth
        sreLeadCardWidthConstraint.constant = cardWidth
        sreLeadCard.isHidden = collapsed
        sreLeadRail.isHidden = !collapsed
        sreLeadDivider.isHidden = !open || collapsed
        cardChrome.adjacentPaneCard = open
        for tab in tabs { tab.sreLead?.chatView?.setCardWidth(cardWidth, deferred: deferChatRewrap) }
    }

    /// GL-20: a resize re-fits the pane only when the page's width really
    /// changed, so an ordinary layout pass costs one comparison.
    func refitSRELeadPaneIfStale() {
        let width = view.bounds.width
        guard abs(width - sreLeadFittedPageWidth) >= 0.5 else { return }
        guard sreLeadPaneIsOpen else {
            sreLeadFittedPageWidth = width
            return
        }
        applySRELeadPaneGeometry(deferChatRewrap: true)
    }

    // MARK: Divider

    func wireSRELeadDivider() {
        sreLeadDivider.isHidden = true
        sreLeadDivider.currentWidth = { [weak self] in self?.sreLeadExpandedPaneWidth ?? 0 }
        sreLeadDivider.onDrag = { [weak self] proposed in self?.dragSRELeadPane(to: proposed) }
        sreLeadDivider.onDragEnd = { [weak self] in self?.endSRELeadPaneDrag() }
        sreLeadDivider.onReset = { [weak self] in self?.resetSRELeadPaneWidth() }
    }

    func dragSRELeadPane(to proposed: CGFloat) {
        sreLeadDragWidth = Self.clampedSRELeadPaneWidth(proposed, pageWidth: view.bounds.width)
        applySRELeadPaneGeometry(deferChatRewrap: true)
    }

    /// The drag ended: the width is saved for every Console page.
    func endSRELeadPaneDrag() {
        guard let width = sreLeadDragWidth else { return }
        sreLeadDragWidth = nil
        AppDefaults.store.set(Double(width), forKey: Self.sreLeadPaneWidthKey)
        applySRELeadPaneGeometry()
    }

    func resetSRELeadPaneWidth() {
        sreLeadDragWidth = nil
        AppDefaults.store.removeObject(forKey: Self.sreLeadPaneWidthKey)
        applySRELeadPaneGeometry()
    }

    // MARK: Rail

    /// The rail, the pane card's shadow and the hero's collapse button. Runs
    /// from `buildSRELeadPane`, after the card is in the pane.
    func buildSRELeadPaneChrome() {
        sreLeadPane.addSubview(sreLeadPaneShadow, positioned: .below, relativeTo: sreLeadCard)
        sreLeadRail.isHidden = true
        sreLeadRail.onExpand = { [weak self] in self?.setSRELeadPaneCollapsed(false, focusComposer: true) }
        sreLeadPane.addSubview(sreLeadRail)
        NSLayoutConstraint.activate([
            sreLeadPaneShadow.leadingAnchor.constraint(equalTo: sreLeadPane.leadingAnchor),
            sreLeadPaneShadow.trailingAnchor.constraint(equalTo: sreLeadPane.trailingAnchor),
            sreLeadPaneShadow.topAnchor.constraint(equalTo: sreLeadPane.topAnchor),
            sreLeadPaneShadow.bottomAnchor.constraint(equalTo: sreLeadPane.bottomAnchor),

            sreLeadRail.leadingAnchor.constraint(equalTo: sreLeadPane.leadingAnchor),
            sreLeadRail.widthAnchor.constraint(equalToConstant: SRELeadPaneRail.width),
            sreLeadRail.topAnchor.constraint(equalTo: sreLeadPane.topAnchor, constant: HelmMetrics.s3),
            sreLeadRail.bottomAnchor.constraint(equalTo: sreLeadPane.bottomAnchor, constant: -HelmMetrics.s3),
        ])

        sreLeadCollapseButton.toolTip = "Collapse SRE Lead to a rail (\u{2318}J brings it back)"
        sreLeadCollapseButton.setAccessibilityLabel("Collapse SRE Lead")
        sreLeadCollapseButton.target = self
        sreLeadCollapseButton.action = #selector(collapseSRELeadClicked)
        sreLeadHero.trailing.addArrangedSubview(sreLeadCollapseButton)
        let insets = sreLeadCollapseButton.alignmentRectInsets
        NSLayoutConstraint.activate([
            sreLeadCollapseButton.widthAnchor.constraint(equalToConstant: 26 - insets.left - insets.right),
            sreLeadCollapseButton.heightAnchor.constraint(equalToConstant: 26 - insets.top - insets.bottom),
        ])
    }

    @objc func collapseSRELeadClicked() {
        setSRELeadPaneCollapsed(true, focusComposer: false)
    }

    /// Folds the pane to its rail or opens it back out. A fold that takes the
    /// composer off screen hands the keyboard to the terminal first, so it
    /// never lands nowhere.
    func setSRELeadPaneCollapsed(_ collapsed: Bool, focusComposer: Bool) {
        guard sreLeadPaneCollapsed != collapsed else {
            if !collapsed, focusComposer { focusSRELeadComposer() }
            return
        }
        if collapsed, let tab = currentTab, tab.sreLead?.chatView?.containsKeyboardFocus == true {
            focusTerminal(of: tab)
        }
        sreLeadPaneCollapsed = collapsed
        applySRELeadPaneGeometry()
        animateSRELeadPaneLayout()
        if !collapsed, focusComposer { focusSRELeadComposer() }
    }

    /// Animates the pane to the geometry just applied - only inside a
    /// window (see `setSRELeadPaneOpen`).
    func animateSRELeadPaneLayout() {
        guard view.window != nil else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = HelmMotion.moveDuration
            ctx.allowsImplicitAnimation = true
            view.layoutSubtreeIfNeeded()
        }
    }

    // MARK: Keyboard

    /// Gives the current tab's composer the keyboard: now if the tab's
    /// session is ready, or the moment it becomes ready.
    func focusSRELeadComposer() {
        guard let tab = currentTab, let state = tab.sreLead else { return }
        guard state.phase == .ready, let chat = state.chatView else {
            state.focusComposerWhenReady = true
            return
        }
        state.focusComposerWhenReady = false
        view.window?.layoutIfNeeded()
        chat.focusComposer()
    }

    /// A session just became ready: honour an open that asked for the
    /// keyboard, if the captain is still on that tab.
    func focusSRELeadComposerIfAsked(for tab: TabModel) {
        guard let state = tab.sreLead, state.focusComposerWhenReady else { return }
        state.focusComposerWhenReady = false
        guard tab === currentTab, !view.isHiddenOrHasHiddenAncestor else { return }
        state.chatView?.focusComposer()
    }

    /// After an answer: back to the composer, but only when the keyboard was
    /// already in this pane or nowhere at all. An answer that lands while the
    /// captain is typing in the terminal leaves the keyboard where it is, and
    /// one that lands while another page is showing never hands the keyboard
    /// to a composer nobody can see.
    func returnKeyboardToSRELeadComposer(in tab: TabModel) {
        guard tab === currentTab, !sreLeadPaneCollapsed, !view.isHiddenOrHasHiddenAncestor,
              let chat = tab.sreLead?.chatView, let window = view.window else { return }
        let responder = window.firstResponder
        let focusIsNowhere = responder == nil || responder === window
        guard focusIsNowhere || chat.containsKeyboardFocus else { return }
        chat.focusComposer()
    }

    /// ⌘J: the terminal and SRE Lead's composer trade the keyboard.
    ///
    /// From the composer it goes to the terminal. From anywhere else it goes
    /// to the composer, opening the pane out of its rail, and starting SRE
    /// Lead for this tab if it has not been started yet.
    @objc func toggleSRELeadFocus(_ sender: Any?) {
        guard let tab = currentTab, canToggleSRELeadFocus else { return }
        if tab.sreLead?.chatView?.containsKeyboardFocus == true, !sreLeadPaneCollapsed {
            focusTerminal(of: tab)
            return
        }
        switch tab.sreLead?.phase ?? .notStarted {
        case .notStarted, .failed:
            // Opens the pane out of its rail too.
            startSRELead(for: tab)
            focusSRELeadComposer()
        case .starting, .ready:
            if sreLeadPaneCollapsed {
                setSRELeadPaneCollapsed(false, focusComposer: true)
            } else {
                focusSRELeadComposer()
            }
        }
    }

    /// Whether ⌘J means anything here: a page with a tab whose SRE Lead can
    /// start or is up. The shared Firstmate console never shows SRE Lead.
    var canToggleSRELeadFocus: Bool {
        guard currentTab != nil, sreLeadButton != nil else { return false }
        return !view.isHiddenOrHasHiddenAncestor
    }

    /// Esc in the composer.
    func leaveSRELeadComposer(in tab: TabModel) {
        guard tab === currentTab else { return }
        focusTerminal(of: tab)
    }
}
