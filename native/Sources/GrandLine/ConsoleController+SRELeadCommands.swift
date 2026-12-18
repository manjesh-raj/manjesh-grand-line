// Grand Line - native macOS app.
//
// Send to terminal for SRE Lead's command blocks (`fm/grandline-sre-lead-phase2`).
//
// The rule lives in `SRELeadSendToTerminal`; this file only reads the tab it
// applies to. The target is the tab's *focused* pane, because that is where
// `focusTerminal(of:)` puts the keyboard, and Return has to land where the
// line was pasted. Nothing here runs a command: the paste holds no Return,
// and the keyboard goes to the terminal so the next Return is the captain's.

import AppKit

extension ConsoleController {

    #if FM_SELFTESTS
    /// Stands in for the PTY's foreground program in a suite whose tab has no
    /// live shell (the per-tab suite's ssh child exits at once).
    nonisolated(unsafe) static var sreLeadForegroundOverrideForTests: String?
    #endif

    /// What a paste into `tab` would land in right now.
    func sreLeadTerminalState(for tab: TabModel) -> SRELeadSendToTerminal.TerminalState {
        let terminal = focusedTerminal(of: tab)
        var name = terminal.foregroundProgramName
        #if FM_SELFTESTS
        if let override = Self.sreLeadForegroundOverrideForTests { name = override }
        #endif
        return SRELeadSendToTerminal.TerminalState(foregroundProcess: name,
                                                   bracketedPaste: terminal.acceptsBracketedPaste)
    }

    /// Whether Send to terminal may paste `command` into `tab` now.
    func sreLeadSendAvailability(for command: String, in tab: TabModel) -> SRELeadSendToTerminal.Availability {
        guard AppLockGate.shared.allows(.terminalFocus) else { return .locked }
        return SRELeadSendToTerminal.availability(command: command,
                                                  terminal: sreLeadTerminalState(for: tab),
                                                  turnRunning: tab.sreLead?.isTurnInFlight ?? false)
    }

    /// Pastes `command` at the focused pane's prompt and hands that pane the
    /// keyboard. Checks everything again first: the button's enabled state is
    /// only as fresh as the last hover.
    @discardableResult
    func sendSRELeadCommand(_ command: String, in tab: TabModel) -> SRELeadSendToTerminal.Availability {
        let availability = sreLeadSendAvailability(for: command, in: tab)
        guard availability.isReady else { return availability }
        let terminal = focusedTerminal(of: tab)
        guard let bytes = SRELeadSendToTerminal.pasteBytes(for: command,
                                                           bracketedPaste: terminal.acceptsBracketedPaste) else {
            return .notOneLine
        }
        terminal.pasteCommandLine(bytes)
        focusTerminal(of: tab)
        return .ready
    }
}
