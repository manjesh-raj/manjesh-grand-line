// Grand Line - native macOS app.
//
// Phase 3 of the SRE Lead redesign (`fm/grandline-sre-lead-phase3`): the
// controller's half of the evidence trail. It joins three things that do not
// know about each other:
//
//  - the tab's `SRELeadBridge`, which numbers each command it finishes,
//  - the conversation's `SRELeadEvidenceStore`, which keeps the output in
//    memory, and
//  - the tab's terminal (`TerminalEvidenceTrail`) and the pane's chat, which
//    show it.
//
// SRE Lead stays read-only: nothing here types into the terminal. Show in
// terminal only scrolls and draws over it.

import AppKit

extension ConsoleController {

    /// A new conversation starts with an empty trail: no excerpts, no pins.
    func attachSRELeadEvidence(to tab: TabModel) {
        guard let state = tab.sreLead else { return }
        let store = SRELeadEvidenceStore()
        state.evidence = store
        state.chatView?.evidenceStore = store
        tab.terminal.removeEvidenceTrail()
        // The markers exist from the first command on, so they are hidden
        // from the moment a bridge can print one.
        TerminalKeywordHighlighter.shared.hideSRELeadMarkers()
        state.bridge?.onCommandCompleted = { [weak self, weak tab] done in
            guard let self, let tab, let store = tab.sreLead?.evidence else { return nil }
            let number = store.record(command: done.command, output: done.output,
                                      startMarker: done.startMarker, endMarker: done.endMarker,
                                      startedAt: done.startedAt, duration: done.duration)
            self.refreshSRELeadEvidencePins(in: tab)
            return number
        }
    }

    /// The conversation ended: its pins and highlight go with it.
    func detachSRELeadEvidence(from tab: TabModel) {
        tab.sreLead?.evidence = nil
        tab.sreLead?.chatView?.evidenceStore = nil
        tab.terminal.removeEvidenceTrail()
    }

    /// One pin per command the store still keeps.
    func refreshSRELeadEvidencePins(in tab: TabModel) {
        guard let store = tab.sreLead?.evidence else {
            tab.terminal.removeEvidenceTrail()
            return
        }
        let trail = tab.terminal.ensureEvidenceTrail()
        trail.onPinClicked = { [weak self, weak tab] number in
            guard let self, let tab else { return }
            self.revealSRELeadEvidence(number, in: tab)
        }
        trail.onHighlightEnded = { [weak tab] in tab?.sreLead?.chatView?.evidenceShowEnded() }
        trail.setPins(store.records.map {
            TerminalEvidencePinSpec(number: $0.number, startMarker: $0.startMarker,
                                    toolTip: Self.pinToolTip(number: $0.number, command: $0.command),
                                    spoken: TerminalEvidencePin.spokenName(number: $0.number, command: $0.command))
        })
    }

    static func pinToolTip(number: Int, command: String) -> String {
        "SRE Lead ran [\(number)]: \(command)\nClick to see the claim that cites it."
    }

    /// Show in terminal: scroll the tab's terminal to the quote, or hand the
    /// pane the kept copy when the terminal no longer has it.
    func showSRELeadEvidence(_ citation: SRELeadCitation, context: Int, in tab: TabModel) -> SRELeadEvidenceShowOutcome {
        guard let store = tab.sreLead?.evidence else { return .unavailable("This conversation has ended.") }
        switch store.lookup(citation.number) {
        case .unknown:
            return .unavailable("SRE Lead ran no command [\(citation.number)] in this conversation.")
        case .dropped:
            return .unavailable("Command [\(citation.number)] is no longer kept.")
        case .kept(let record):
            let trail = tab.terminal.ensureEvidenceTrail()
            // An empty quote is the timeline's Show output: the whole command.
            let quote = citation.quote.isEmpty ? nil : citation.quote
            if let unavailable = trail.show(startMarker: record.startMarker, endMarker: record.endMarker,
                                            quote: quote, context: context) {
                return .excerpt(record, reason: unavailable.reason)
            }
            return .inTerminal
        }
    }

    func setSRELeadEvidenceContext(_ context: Int, in tab: TabModel) {
        tab.terminal.evidenceTrail?.setContext(context)
    }

    /// Back to answer: the terminal goes back to where it was.
    func endSRELeadEvidenceShow(in tab: TabModel) {
        tab.terminal.evidenceTrail?.endHighlight(restoringScroll: true)
    }

    /// A pin was clicked: open the pane if it is folded, and point at the
    /// claim that cites that command.
    func revealSRELeadEvidence(_ number: Int, in tab: TabModel) {
        guard tab === currentTab, let chat = tab.sreLead?.chatView else { return }
        if sreLeadPaneCollapsed { setSRELeadPaneCollapsed(false, focusComposer: false) }
        chat.revealEvidence(number: number)
    }

    /// The chat's evidence closures, set once when the chat is built.
    func wireSRELeadEvidence(_ chat: SRELeadChatView, for tab: TabModel) {
        chat.onShowEvidence = { [weak self, weak tab] citation, context in
            guard let self, let tab else { return .unavailable("This conversation has ended.") }
            return self.showSRELeadEvidence(citation, context: context, in: tab)
        }
        chat.onEvidenceContextChanged = { [weak self, weak tab] context in
            guard let self, let tab else { return }
            self.setSRELeadEvidenceContext(context, in: tab)
        }
        chat.onBackToAnswer = { [weak self, weak tab] in
            guard let self, let tab else { return }
            self.endSRELeadEvidenceShow(in: tab)
        }
    }
}
