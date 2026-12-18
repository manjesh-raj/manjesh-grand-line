// Grand Line - native macOS app.
//
// GL-36, part of `ConsoleController`'s decomposition, and the single largest
// piece of it: the SRE Lead pane. Per-tab investigation state
// (`SRELeadTabState` on `TabModel`), the shared slide-open pane and its empty
// state, the concurrency cap, the chat wiring, postmortem generation, and the
// carded-terminal treatment the pane's presence switches on.
//
// The report's own framing (section 6) was that this is one of seven
// separable features living inside a 2,300-line object. It is separable in
// the sense that matters - nothing outside this file needs to know how any of
// it works - while still needing the current tab, the toolbar's status
// control and the terminal card's geometry, which is why it is an extension
// on the controller rather than a free-standing coordinator: a coordinator
// would need all three handed to it and would buy nothing beyond the file
// boundary this already gives.
//
// Split out verbatim; no statement here changed in the move. See
// `ConsoleController.swift`'s header.

import AppKit
import SwiftTerm

extension ConsoleController {

    // MARK: SRE Lead (`fm/grandline-sre-lead-per-tab`: per-tab state on
    // `TabModel.sreLead` - see `SRELeadTabState.swift`'s header. This
    // section owns only the shared chrome: the pill, the pane, the header,
    // and the empty state - every method below operates on a specific
    // `TabModel`, never a page-level phase.

    func buildSRELeadPane() {
        sreLeadPane.translatesAutoresizingMaskIntoConstraints = false
        sreLeadPane.wantsLayer = true
        sreLeadPane.clipsToBounds = true

        sreLeadCard.translatesAutoresizingMaskIntoConstraints = false
        sreLeadCard.wantsLayer = true
        // The card clips, which is what gives every child below rounded
        // corners for free. A layer that masks cannot also cast a shadow, so
        // this card's elevation is drawn by `sreLeadPaneShadow` behind it and,
        // for the sliver that falls past the pane's leading edge, by
        // `cardChrome` (`ConsoleCardChrome.adjacentPaneCardRect`).
        sreLeadCard.clipsToBounds = true
        sreLeadPane.addSubview(sreLeadCard)

        sreLeadHeader.translatesAutoresizingMaskIntoConstraints = false
        sreLeadHeader.wantsLayer = true
        sreLeadCard.addSubview(sreLeadHeader)

        // Sre-2: the hero is the whole header, and it has its own edge, so
        // the divider stays at zero height.
        sreLeadHeaderDivider.translatesAutoresizingMaskIntoConstraints = false
        sreLeadHeaderDivider.wantsLayer = true
        sreLeadHeaderDivider.isHidden = true
        sreLeadCard.addSubview(sreLeadHeaderDivider)

        sreLeadHero.set(title: "SRE Lead", subtitle: sreLeadHeroSubtitle)
        sreLeadHeader.addSubview(sreLeadHero)
        sreLeadHero.trailing.addArrangedSubview(sreLeadStatusPill)

        sreLeadGeneratePostmortemButton.toolTip = "Generate Postmortem. " + AITransparency.willSendToClaude("this incident's transcript")
        sreLeadGeneratePostmortemButton.setAccessibilityLabel("Generate Postmortem")
        sreLeadGeneratePostmortemButton.target = self
        sreLeadGeneratePostmortemButton.action = #selector(generatePostmortemClicked)
        sreLeadGeneratePostmortemButton.isHidden = true
        sreLeadHero.trailing.addArrangedSubview(sreLeadGeneratePostmortemButton)
        sreLeadStatusPill.label.setContentCompressionResistancePriority(.required, for: .horizontal)
        let insets = sreLeadGeneratePostmortemButton.alignmentRectInsets
        NSLayoutConstraint.activate([
            sreLeadGeneratePostmortemButton.widthAnchor.constraint(equalToConstant: 26 - insets.left - insets.right),
            sreLeadGeneratePostmortemButton.heightAnchor.constraint(equalToConstant: 26 - insets.top - insets.bottom),
        ])

        // The card's width is set with the pane's
        // (`applySRELeadPaneGeometry`), so it fills the pane apart from the
        // workspace padding at its trailing edge.
        sreLeadCardWidthConstraint = sreLeadCard.widthAnchor.constraint(equalToConstant: Self.sreLeadPaneDefaultWidth - HelmMetrics.s3)
        NSLayoutConstraint.activate([
            // Its leading edge sits flush with the pane's, so the gap between
            // the two panels is entirely the terminal card's own trailing
            // inset (`ConsoleCardChrome.terminalCardRect`) - one
            // `HelmMetrics.s3` gap, not two stacked halves of one. Only the
            // leading edge is pinned: a closed or folded pane clips the card
            // instead of squeezing the chat inside it.
            sreLeadCard.leadingAnchor.constraint(equalTo: sreLeadPane.leadingAnchor),
            sreLeadCardWidthConstraint,
            sreLeadCard.topAnchor.constraint(equalTo: sreLeadPane.topAnchor, constant: HelmMetrics.s3),
            sreLeadCard.bottomAnchor.constraint(equalTo: sreLeadPane.bottomAnchor, constant: -HelmMetrics.s3),

            sreLeadHeader.leadingAnchor.constraint(equalTo: sreLeadCard.leadingAnchor),
            sreLeadHeader.trailingAnchor.constraint(equalTo: sreLeadCard.trailingAnchor),
            sreLeadHeader.topAnchor.constraint(equalTo: sreLeadCard.topAnchor),

            sreLeadHero.leadingAnchor.constraint(equalTo: sreLeadHeader.leadingAnchor),
            sreLeadHero.trailingAnchor.constraint(equalTo: sreLeadHeader.trailingAnchor),
            sreLeadHero.topAnchor.constraint(equalTo: sreLeadHeader.topAnchor),
            sreLeadHero.bottomAnchor.constraint(equalTo: sreLeadHeader.bottomAnchor),

            sreLeadHeaderDivider.leadingAnchor.constraint(equalTo: sreLeadCard.leadingAnchor),
            sreLeadHeaderDivider.trailingAnchor.constraint(equalTo: sreLeadCard.trailingAnchor),
            sreLeadHeaderDivider.topAnchor.constraint(equalTo: sreLeadHeader.bottomAnchor),
            sreLeadHeaderDivider.heightAnchor.constraint(equalToConstant: 0),
        ])

        buildSRELeadEmptyState()
        buildSRELeadPaneChrome()
    }

    func buildSRELeadEmptyState() {
        sreLeadEmptyStateView.translatesAutoresizingMaskIntoConstraints = false
        sreLeadEmptyStateView.wantsLayer = true
        sreLeadEmptyStateView.isHidden = true
        sreLeadCard.addSubview(sreLeadEmptyStateView)

        sreLeadEmptyStateLabel.setScaledFont(ofSize: 12)
        sreLeadEmptyStateLabel.alignment = .center
        sreLeadEmptyStateLabel.lineBreakMode = .byWordWrapping
        sreLeadEmptyStateLabel.maximumNumberOfLines = 0
        sreLeadEmptyStateLabel.translatesAutoresizingMaskIntoConstraints = false
        sreLeadEmptyStateView.addSubview(sreLeadEmptyStateLabel)

        sreLeadEmptyStateButton.title = "Start SRE Lead for This Tab"
        sreLeadEmptyStateButton.controlSize = .small
        sreLeadEmptyStateButton.target = self
        sreLeadEmptyStateButton.action = #selector(startSRELeadForCurrentTabClicked)
        sreLeadEmptyStateButton.translatesAutoresizingMaskIntoConstraints = false
        sreLeadEmptyStateView.addSubview(sreLeadEmptyStateButton)

        NSLayoutConstraint.activate([
            sreLeadEmptyStateView.leadingAnchor.constraint(equalTo: sreLeadCard.leadingAnchor),
            sreLeadEmptyStateView.trailingAnchor.constraint(equalTo: sreLeadCard.trailingAnchor),
            sreLeadEmptyStateView.topAnchor.constraint(equalTo: sreLeadHeaderDivider.bottomAnchor),
            sreLeadEmptyStateView.bottomAnchor.constraint(equalTo: sreLeadCard.bottomAnchor),

            sreLeadEmptyStateLabel.leadingAnchor.constraint(equalTo: sreLeadEmptyStateView.leadingAnchor, constant: 20),
            sreLeadEmptyStateLabel.trailingAnchor.constraint(equalTo: sreLeadEmptyStateView.trailingAnchor, constant: -20),
            sreLeadEmptyStateLabel.centerYAnchor.constraint(equalTo: sreLeadEmptyStateView.centerYAnchor, constant: -16),

            sreLeadEmptyStateButton.centerXAnchor.constraint(equalTo: sreLeadEmptyStateView.centerXAnchor),
            sreLeadEmptyStateButton.topAnchor.constraint(equalTo: sreLeadEmptyStateLabel.bottomAnchor, constant: 12),
        ])
    }

    /// How many tabs on this page currently have SRE Lead actively running
    /// (`.starting` or `.ready` - not `.notStarted`/`.failed`, neither of
    /// which holds a live bridge/process). Backs the 5-tab cap.
    func activeSRELeadTabCount() -> Int {
        tabs.reduce(into: 0) { count, tab in
            switch tab.sreLead?.phase {
            case .some(.starting), .some(.ready): count += 1
            default: break
            }
        }
    }

    /// The toolbar pill's click action - operates on `currentTab`, never a
    /// page-level phase (`fm/grandline-sre-lead-per-tab`). Dedups exactly
    /// like `connectSSHIfNeeded`'s `tabs.isEmpty` guard dedups a host
    /// reconnect: a click while a spawn is already in flight (`.starting`)
    /// is ignored rather than racing a second `SRELead.setUp` for this tab.
    ///
    /// With the pane folded to its rail, a click opens it back out rather
    /// than stopping a session the captain can only see the rail of.
    @objc func toggleSRELead() {
        guard let tab = currentTab else { return }
        let phase = tab.sreLead?.phase ?? .notStarted
        if sreLeadPaneCollapsed, phase == .starting || phase == .ready {
            setSRELeadPaneCollapsed(false, focusComposer: true)
            return
        }
        switch phase {
        case .starting:
            return
        case .ready:
            tearDownSRELead(for: tab)
        case .notStarted, .failed:
            startSRELead(for: tab)
            focusSRELeadComposer()
        }
    }

    /// The pane's own empty-state "Start SRE Lead for This Tab" button -
    /// the second entry point into `startSRELead(for:)` alongside the
    /// toolbar pill, so a captain who switches to a not-yet-started tab
    /// while the pane is already open (showing another tab's transcript)
    /// doesn't have to reach for the toolbar.
    @objc func startSRELeadForCurrentTabClicked() {
        guard let tab = currentTab, (tab.sreLead?.phase ?? .notStarted) != .starting else { return }
        startSRELead(for: tab)
        focusSRELeadComposer()
    }

    /// The Straw Hat crew's `open_sre_lead` handoff (phase 3, M3.2).
    ///
    /// A third entry point beside the toolbar pill and the pane's own
    /// empty-state button, and named for its caller so the wiring is
    /// greppable - but it starts nothing that those two do not, and it
    /// **never connects anything**: the handoff only ever reaches a host page
    /// whose session is already live (`AppShellController.openSRELeadForCrew`
    /// resolves that), so this only has to open the pane on the tab that page
    /// is already showing.
    ///
    /// Returns whether there was a tab to open it on. A page with no tab yet
    /// is a real "nothing happened", and the crew's link row says so rather
    /// than looking like it worked.
    @discardableResult
    func openSRELeadFromCrewHandoff() -> Bool {
        guard let tab = currentTab else { return false }
        switch tab.sreLead?.phase ?? .notStarted {
        case .starting, .ready:
            // Already up - the handoff's job was to bring the captain here,
            // and it has. Toggling it off would be the opposite of what the
            // link says it does.
            setSRELeadPaneOpen(true)
            setSRELeadPaneCollapsed(false, focusComposer: true)
        case .notStarted, .failed:
            startSRELead(for: tab)
            focusSRELeadComposer()
        }
        return true
    }

    /// Starts a brand-new, fully independent SRE Lead investigation for
    /// `tab` - its own `SRELeadSession`/`SRELeadBridge` (bridge target is
    /// `tab` itself, never any other tab's terminal) /`SRELeadRunner`, and
    /// its own chat view. Refuses to start a 6th concurrent session on this
    /// page (`sreLeadMaxConcurrent`) with a clear alert rather than silently
    /// queuing or silently refusing.
    func startSRELead(for tab: TabModel) {
        if activeSRELeadTabCount() >= sreLeadMaxConcurrent {
            showSRELeadCapReachedAlert()
            return
        }

        let state = tab.sreLead ?? SRELeadTabState()
        tab.sreLead = state
        // Every caller is the captain asking for SRE Lead, so it opens at
        // full width even if this page's pane was folded to its rail.
        if tab === currentTab { sreLeadPaneCollapsed = false }

        guard let claude = SRELead.resolveClaude() else {
            state.phase = .failed
            state.focusComposerWhenReady = false
            updateSRELeadControls()
            showSRELeadError("claude CLI not found on PATH.", in: tab)
            return
        }

        state.phase = .starting
        updateSRELeadControls()

        DispatchQueue.global(qos: .userInitiated).async { [weak self, weak tab] in
            let result = SRELead.setUp()
            DispatchQueue.main.async {
                guard let self, let tab, let state = tab.sreLead else { return }
                switch result {
                case .success(let session):
                    state.session = session
                    state.bridge = SRELeadBridge(bridgeDir: session.bridgeDir, target: tab)
                    // `fm/grandline-k8s-context-badge`: refuse rather than
                    // collide with the context/namespace badge's own
                    // in-flight command on this same tab - see
                    // `SRELeadBridge.isTerminalBusyElsewhere`'s doc comment.
                    state.bridge?.isTerminalBusyElsewhere = { [weak self, weak tab] in
                        guard let self, let tab else { return false }
                        return self.isTabBusy(tab.id, excluding: .sreLead)
                    }
                    // F8: a runbook that runs through this tab's bridge
                    // attaches itself to an active incident on this host. The
                    // bridge only *observes* the run - see its
                    // `onRunbookRun` doc comment.
                    state.bridge?.onRunbookRun = { [weak self] event in
                        self?.noteRunbookRun(name: event.name, ran: event.ran, total: event.total,
                                             ok: event.ok, refused: event.refused)
                    }
                    state.bridge?.start()
                    state.runner = SRELeadRunner(session: session, claude: claude)
                    let chat = state.chatView ?? self.makeSRELeadChat(for: tab)
                    state.chatView = chat
                    chat.clearMessages()
                    self.attachSRELeadEvidence(to: tab)
                    // Sre-2: the empty state says what to ask; the divider only marks the start.
                    chat.append(SRELeadMessage(role: .status, text: "SRE Lead is ready."))
                    chat.setInputEnabled(true)
                    state.phase = .ready
                    self.updateSRELeadControls()
                    self.focusSRELeadComposerIfAsked(for: tab)
                case .failure(let error):
                    state.phase = .failed
                    state.focusComposerWhenReady = false
                    self.updateSRELeadControls()
                    self.showSRELeadError(error.message, in: tab)
                }
            }
        }
    }

    /// The chat view's input submits here - the native equivalent of the
    /// old tmux pane's "just type into the terminal" entry point, now with a
    /// real input field instead of the captain having to click into a raw
    /// `claude` TUI first. Scoped to `tab`'s own runner/chat, so two tabs'
    /// turns can never cross-talk.
    ///
    /// Sre-2: while the turn runs the header pill says Working, the chat shows
    /// a working card with the elapsed time and the send button turns into
    /// Stop. `appendQuestion: false` is Try again, which asks the last
    /// question again without a second copy of it in the thread.
    func handleSRELeadSubmit(_ text: String, in tab: TabModel, appendQuestion: Bool = true) {
        guard let state = tab.sreLead, let runner = state.runner, let chat = state.chatView,
              !state.isTurnInFlight else { return }
        if appendQuestion { chat.append(SRELeadMessage(role: .user, text: text)) }
        let started = Date()
        state.turnID += 1
        let turn = state.turnID
        state.turnStartedAt = started
        state.lastQuestion = text
        // Phase 4: the commands this turn runs are the store's numbers from
        // here on, which the answer's timeline lists.
        let store = state.evidence
        let firstNumber = store?.nextNumber
        chat.setInputEnabled(false)
        chat.setWorking(since: started)
        if tab === currentTab { updateSRELeadStatusPill(phase: state.phase) }
        runner.ask(text) { [weak self, weak chat, weak tab, weak state] result in
            guard let chat else { return }
            // A reply to a turn the captain stopped, or to an earlier turn:
            // nobody is waiting for it.
            guard let state, state.turnID == turn, state.isTurnInFlight else { return }
            state.turnStartedAt = nil
            chat.setWorking(since: nil)
            if let self, let tab, tab === self.currentTab { self.updateSRELeadStatusPill(phase: state.phase) }
            switch result {
            case .success(let reply):
                var answer = SRELeadMessage(role: .assistant, text: reply,
                                            elapsed: Date().timeIntervalSince(started))
                if let store, let firstNumber, state.evidence === store {
                    answer.commandNumbers = Array(firstNumber..<store.nextNumber)
                }
                chat.append(answer)
                // F8 (incident mode): a completed turn is one of the three
                // things that attach themselves to an active incident on this
                // host. Only ever a real reply - a failed turn is an error in
                // this tab's own chat, not something that happened to the
                // cluster - and a no-op when no incident is running.
                if let self, let tab { self.noteSRELeadTurn(question: text, tab: tab) }
                // fm/grandline-notification-center (#7): a reply that lands
                // while this tab isn't the one on screen (a different tab
                // selected, or this whole host page hidden) is exactly the
                // "SRE Lead answered on a tab you're not looking at" signal
                // - a reply landing on the tab the captain is already
                // watching needs no notification at all.
                if let self, let tab, tab !== self.currentTab || self.view.isHidden {
                    self.onSRELeadReplyWhileBackground?(tab)
                }
            case .failure(let error):
                chat.append(SRELeadMessage(role: .error, text: error.message, retryable: true))
            }
            chat.setInputEnabled(true)
            // Back to the composer, so the next question is one keystroke
            // away. This used to hand first responder to the chat view
            // itself, which does not accept it, so the window took the
            // keyboard and the captain had to click the composer again
            // (`fm/grandline-sre-lead-redesign`).
            guard let self, let tab else { return }
            self.returnKeyboardToSRELeadComposer(in: tab)
        }
    }

    /// Sre-2's Stop: ends the turn in flight. The reply, if one still
    /// arrives, is dropped (`turnID`), and the thread says the turn was
    /// stopped rather than showing an error card.
    func stopSRELeadTurn(in tab: TabModel) {
        guard let state = tab.sreLead, state.isTurnInFlight, let chat = state.chatView else { return }
        state.turnStartedAt = nil
        state.runner?.cancel()
        chat.setWorking(since: nil)
        chat.append(SRELeadMessage(role: .status, text: "Stopped. Ask again when you're ready."))
        chat.setInputEnabled(true)
        if tab === currentTab { updateSRELeadStatusPill(phase: state.phase) }
    }

    /// The header's second line: the host SRE Lead reads, and that it only
    /// ever runs read-only kubectl there.
    var sreLeadHeroSubtitle: String {
        "\(hostIdentity?.label ?? "This Mac") \u{00B7} read-only kubectl"
    }

    func showSRELeadError(_ message: String, in tab: TabModel) {
        let state = tab.sreLead ?? SRELeadTabState()
        tab.sreLead = state
        let chat = state.chatView ?? makeSRELeadChat(for: tab)
        state.chatView = chat
        chat.append(SRELeadMessage(role: .error, text: message))
        if tab === currentTab { updateSRELeadPaneContent() }
    }

    /// One alert for the 5-tab cap (task brief: "a clear, non-crashing
    /// message telling the captain to stop one of the other 5 first, rather
    /// than silently queuing or silently refusing").
    func showSRELeadCapReachedAlert() {
        // UI-61: the app's own notice, not a system `NSAlert`.
        HelmConfirm.notice(
            title: "SRE Lead limit reached",
            body: "Up to \(sreLeadMaxConcurrent) tabs on this host page can run SRE Lead at the same time. "
                + "Stop SRE Lead on another tab before starting a new one.",
            symbol: "exclamationmark.circle.fill",
            hue: .amber)
    }

    /// Refreshes the toolbar button, the pane's visible content, the Generate
    /// Postmortem button, and the button's tooltip - all four always derived
    /// from `currentTab`, called from every place that changes which tab is
    /// selected or changes that tab's own SRE Lead phase.
    ///
    /// No `applyTheme` call for the button any more: a `HelmButton` owns its
    /// own `ThemeManager` observation and re-derives every colour itself, and
    /// `tint` is a `HelmTint` case rather than a resolved hex, so the phase's
    /// colour follows a theme change with nothing to push.
    func updateSRELeadControls() {
        guard let tab = currentTab else { return }
        let phase = tab.sreLead?.phase ?? .notStarted
        sreLeadButton?.title = phase.text
        sreLeadButton?.symbolName = phase.symbol
        sreLeadButton?.tint = phase.tint
        updateSRELeadPaneContent()
        updateGeneratePostmortemButton()
        updateSRELeadButtonTooltip(for: tab)
    }

    /// Explains the button's disabled-in-spirit cap state up front, rather
    /// than only after an attempt bounces off the alert above.
    func updateSRELeadButtonTooltip(for tab: TabModel) {
        let phase = tab.sreLead?.phase ?? .notStarted
        if (phase == .notStarted || phase == .failed), activeSRELeadTabCount() >= sreLeadMaxConcurrent {
            sreLeadButton?.toolTip = "SRE Lead limit reached (\(sreLeadMaxConcurrent) tabs) - stop SRE Lead on another tab first."
        } else {
            sreLeadButton?.toolTip = "Toggle the SRE Lead investigation pane"
        }
    }

    /// Shows whichever tab is currently selected inside `sreLeadPane`: its
    /// own chat (started/starting/failed-with-error) if it has one, or the
    /// shared empty state otherwise - never another tab's chat. Every other
    /// tab's chat is hidden, the same "hide, don't rebuild" convention this
    /// app uses everywhere else.
    ///
    /// This is also the single place that decides whether the pane is open
    /// at all: it tracks the *currently selected* tab's own `sreLead` state,
    /// not "does any tab on this page have SRE Lead state" - a fresh or
    /// duplicated tab with no `sreLead` state must show a fully closed pane
    /// (no pane, not even the empty state), regardless of what a sibling tab
    /// is doing. Called from every place that changes which tab is selected
    /// or changes that tab's own SRE Lead phase (`updateSRELeadControls`),
    /// plus directly wherever a tab's own state changes without also
    /// touching the currently-selected tab's controls.
    func updateSRELeadPaneContent() {
        guard let current = currentTab else {
            sreLeadEmptyStateView.isHidden = true
            setSRELeadPaneOpen(false)
            return
        }
        for tab in tabs {
            tab.sreLead?.chatView?.isHidden = (tab !== current)
        }
        sreLeadEmptyStateView.isHidden = (current.sreLead?.chatView != nil)
        sreLeadHero.set(title: "SRE Lead", subtitle: sreLeadHeroSubtitle)
        current.sreLead?.chatView?.hostLabel = hostIdentity?.label ?? "this Mac"
        updateSRELeadStatusPill(phase: current.sreLead?.phase ?? .notStarted)
        setSRELeadPaneOpen(current.sreLead != nil)
    }

    /// The panel header's phase chip. `.notStarted` never renders - the panel
    /// is only ever visible for a tab that has SRE Lead state at all, so
    /// there is no state where "not started" is the honest label for what the
    /// captain is looking at.
    func updateSRELeadStatusPill(phase: SRELeadPhase) {
        let text: String
        switch phase {
        case .notStarted: text = ""
        case .starting: text = "Starting\u{2026}"
        case .ready: text = currentTab?.sreLead?.isTurnInFlight == true ? "Working" : "Ready"
        case .failed: text = "Failed"
        }
        sreLeadStatusPill.isHidden = text.isEmpty
        guard !text.isEmpty else { return }
        let tint: HelmTint = text == "Working" ? .warn : (phase.tint ?? .neutral)
        sreLeadStatusPill.configure(text: text.uppercased(), tint: tint, theme: theme)
    }

    /// Turns the bordered-terminal-card look on - one condition, evaluated in
    /// one place, for the one thing it decides.
    ///
    /// Two reasons the card shows. The pane being up is the original one
    /// (`fm/grandline-sre-lead-app-feel`). Daylight §6.13 is the second: that
    /// palette's page ground is warm `paper`, so a terminal with no card has
    /// no boundary at all, and the spec asks for the card permanently there.
    /// The theme split made that rule general: the card shows whenever the
    /// terminal scheme's cells differ from the app theme's page ground, which
    /// is every app theme with its companion and most overrides.
    /// `terminalInset > 0` is what keeps the shared Firstmate console out of
    /// it in every palette - it has no margin for a card to live in, by
    /// design, so its own Shell tab stays flush at full column count.
    ///
    /// This is deliberately **not** a frame change: `terminalInset` is already
    /// permanent, so all that happens here is that a decorative overlay
    /// becomes visible and repaints (`ConsoleCardChrome.swift`'s header). No
    /// `TerminalView` is touched, which is what keeps a captain's scrollback
    /// intact across a toggle - covered by `SRELeadPerTabSelfTest`'s
    /// `scrollbackSurvivesSRELeadToggle` case. That stays true of the theme
    /// switch this now also reacts to, for exactly the same reason. (The
    /// pane itself does narrow the terminal now that it sits beside it - see
    /// `ConsoleController+SRELeadPane.swift` - and patch 9 is what keeps the
    /// text intact through that resize.)
    func updateTerminalCardStyle(carded: Bool) {
        sreLeadPaneIsOpen = carded
        refreshTerminalCardChrome()
    }

    /// Re-evaluates the card's visibility and geometry from the state already
    /// recorded, so a theme change can reach it without pretending to know
    /// whether a pane is open.
    func refreshTerminalCardChrome() {
        cardChrome.pad = cardMargin
        cardChrome.adjacentPaneCard = sreLeadPaneIsOpen
        // Con-1: every Console page has the margin now, and the terminal is
        // always a card - the shared console included, in every palette.
        cardChrome.isHidden = !(sreLeadPaneIsOpen || terminalInset > 0)
        cardChrome.needsDisplay = true
    }

    /// The pane header's "Generate Postmortem" button is only ever shown
    /// once the *current* tab's chat has a real assistant reply to
    /// summarize (`SRELeadChatView.hasRealExchange`) - wired to fire on
    /// every `append`/`clearMessages` via `chat.onMessagesChanged` (see
    /// `makeSRELeadChat`), and called directly after `startSRELead`'s own
    /// session-open/session-fail transitions since those don't append
    /// through the normal submit path.
    func updateGeneratePostmortemButton() {
        sreLeadGeneratePostmortemButton.isHidden = !(currentTab?.sreLead?.chatView?.hasRealExchange ?? false)
    }

    /// "Generate Postmortem": summarizes the *current* tab's own
    /// investigation transcript into a structured markdown document via one
    /// non-interactive `claude -p` call (`SRELeadPostmortem.generate`), then
    /// saves it into the same `DocsRunbookStore` postmortems store phase 1
    /// built (`DocsRunbookStore.createPostmortem`) - browsable at the
    /// standalone Postmortems destination (`fm/grandline-docs-split-
    /// runbooks-postmortems`), not a Docs tab any more. A failure here only ever
    /// appends an error message to that tab's own chat feed - the
    /// investigation transcript itself is never touched, so the captain can
    /// retry with nothing lost.
    @objc func generatePostmortemClicked() {
        guard let tab = currentTab, let chat = tab.sreLead?.chatView, chat.hasRealExchange,
              sreLeadGeneratePostmortemButton.isEnabled else { return }
        let transcript = chat.transcriptForPostmortem
        let hostLabel = tab.name

        sreLeadGeneratePostmortemButton.isEnabled = false
        chat.append(SRELeadMessage(role: .status, text: "Generating postmortem\u{2026}"))

        SRELeadPostmortem.generate(hostLabel: hostLabel, transcript: transcript) { [weak self, weak chat] result in
            guard let self, let chat else { return }
            self.sreLeadGeneratePostmortemButton.isEnabled = true
            switch result {
            case .success(let markdown):
                let title = DocsRunbookStore.titleFromContent(markdown, fallback: "Postmortem - \(hostLabel)")
                let saved = self.docsRunbookStore.createPostmortem(title: title, content: markdown)
                chat.append(SRELeadMessage(role: .status, text: "Postmortem saved: \u{201C}\(saved.title)\u{201D} - see Postmortems."))
            case .failure(let error):
                chat.append(SRELeadMessage(role: .error, text: "Couldn't generate the postmortem: \(error.message). You can try again."))
            }
        }
    }

    /// Tears down `tab`'s own SRE Lead session (bridge, in-flight `claude`
    /// process, scratch dir) and removes its chat - never another tab's.
    /// Called from the pill's toggle-off click and, unconditionally, from
    /// `closeTab` for whichever tab is being closed. Whether the shared pane
    /// ends up open or closed is decided entirely by `updateSRELeadControls`/
    /// `updateSRELeadPaneContent` off the *currently selected* tab's own
    /// state (see that method's doc comment) - tearing down a background
    /// tab's session never touches the pane a captain is actually looking
    /// at, and tearing down the current tab's own session closes the pane
    /// immediately since its `sreLead` is now `nil`.
    func tearDownSRELead(for tab: TabModel) {
        guard let state = tab.sreLead else { return }
        detachSRELeadEvidence(from: tab)
        state.tearDownSession()
        state.chatView?.removeFromSuperview()
        tab.sreLead = nil

        if tab === currentTab {
            sreLeadGeneratePostmortemButton.isEnabled = true
            updateSRELeadControls()
        }
    }

    func makeSRELeadChat(for tab: TabModel) -> SRELeadChatView {
        let chat = SRELeadChatView(frame: .zero)
        chat.isHidden = true
        chat.onSubmit = { [weak self, weak tab] text in
            guard let self, let tab else { return }
            self.handleSRELeadSubmit(text, in: tab)
        }
        chat.onMessagesChanged = { [weak self, weak tab] in
            guard let self, let tab, tab === self.currentTab else { return }
            self.updateGeneratePostmortemButton()
        }
        chat.onStop = { [weak self, weak tab] in
            guard let self, let tab else { return }
            self.stopSRELeadTurn(in: tab)
        }
        chat.onRetry = { [weak self, weak tab] in
            guard let self, let tab, let question = tab.sreLead?.lastQuestion else { return }
            self.handleSRELeadSubmit(question, in: tab, appendQuestion: false)
        }
        chat.onEscape = { [weak self, weak tab] in
            guard let self, let tab else { return }
            self.leaveSRELeadComposer(in: tab)
        }
        // Phase 2: a command block's Send to terminal pastes into this tab.
        chat.commandSendAvailability = { [weak self, weak tab] command in
            guard let self, let tab else { return .notAShell(nil) }
            return self.sreLeadSendAvailability(for: command, in: tab)
        }
        chat.onSendCommand = { [weak self, weak tab] command in
            guard let self, let tab else { return .notAShell(nil) }
            return self.sendSRELeadCommand(command, in: tab)
        }
        wireSRELeadEvidence(chat, for: tab)
        chat.hostLabel = hostIdentity?.label ?? "this Mac"
        chat.setCardWidth(sreLeadExpandedCardWidth)
        chat.setInputEnabled(false)
        sreLeadCard.addSubview(chat)
        NSLayoutConstraint.activate([
            chat.leadingAnchor.constraint(equalTo: sreLeadCard.leadingAnchor),
            chat.trailingAnchor.constraint(equalTo: sreLeadCard.trailingAnchor),
            chat.topAnchor.constraint(equalTo: sreLeadHeaderDivider.bottomAnchor),
            chat.bottomAnchor.constraint(equalTo: sreLeadCard.bottomAnchor),
        ])
        chat.applyTheme(theme)
        return chat
    }

    func setSRELeadPaneOpen(_ open: Bool) {
        // The card look and the pane are the same state, so they are switched
        // together. The pane takes its width from the terminal
        // (`applySRELeadPaneGeometry`), and both slide in one animation.
        updateTerminalCardStyle(carded: open)
        applySRELeadPaneGeometry()

        // **Only animate into a window.** This runs from `applyTheme` by way
        // of `updateSRELeadControls`, and `ThemeManager.observe` fires
        // synchronously at registration - which for this controller is inside
        // `loadView`, long before its view is in a window. Forcing a layout
        // pass there is both pointless (nothing can see it) and the documented
        // route to AppKit's `Expression N unable to find variable ... in engine
        // 0x0`: a view outside a window has no layout engine for the animation
        // group's forced pass to run against.
        //
        // Seen as a hard crash (SIGABRT) on CI's window-backed lane, from a
        // suite that builds a shell and assigns it as a window's
        // `contentViewController` - so the controller's own view genuinely has
        // no window at the moment the theme observer first fires. It does not
        // reproduce on a developer machine, which is the usual shape of a race
        // that a slower host loses.
        //
        // With no window the constant above is enough: AppKit lays the view out
        // when it is added to one, and arrives at the same geometry.
        animateSRELeadPaneLayout()
    }
}
