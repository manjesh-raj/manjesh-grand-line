// Grand Line - native macOS app.
//
// Phase 3 of the SRE Lead redesign (`fm/grandline-sre-lead-phase3`): the
// evidence trail end to end, through the real `ConsoleController`, the real
// `SRELeadBridge` and the tab's real `CockpitTerminalView`, headless (no
// window, as the rest of `SRELeadPerTabSelfTest`).
//
// The tab's ssh child exits at once, so nothing would echo a command the
// bridge types. The case prints what a shell would - the typed line, the two
// markers and the output - straight into the terminal with `feed`, which is
// the same buffer the bridge and Show in terminal read.

#if FM_SELFTESTS
import AppKit
import SwiftTerm

extension SRELeadPerTabSelfTest {

    static let evidenceCases: [(String, () -> String?)] = [
        ("evidenceRunsThroughTheBridgeAndIsChecked", test_evidenceRunsThroughTheBridgeAndIsChecked),
        ("evidenceRowsKeepTheQuoteWholeAtEveryWidth", test_evidenceRowsKeepTheQuoteWholeAtEveryWidth),
    ]

    static let evidenceQuote = "FATAL: unsupported sslmode \"prefer\""

    private static func writeReply(_ reply: String, in dir: URL) -> URL? {
        let replyFile = dir.appendingPathComponent("reply.json")
        guard let json = try? JSONSerialization.data(withJSONObject: ["result": reply, "is_error": false,
                                                                      "session_id": "s"]),
              (try? json.write(to: replyFile)) != nil else { return nil }
        let script = dir.appendingPathComponent("claude.sh")
        try? "#!/bin/sh\ncat > /dev/null\ncat '\(replyFile.path)'\n".write(to: script, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return script
    }

    struct BridgeRun {
        let start: String
        let end: String
        let response: [String: Any]
    }

    struct BridgeRunFailure: Error {
        let message: String
    }

    /// Writes a request the way the MCP tool does, lets the real bridge type
    /// it, prints what a shell would (the typed line, the markers, the
    /// output), and reads the bridge's response back.
    static func runThroughBridge(command: String, output: [String], bridge: SRELeadBridge, bridgeDir: URL,
                                 view: CockpitTerminalView) -> Result<BridgeRun, BridgeRunFailure> {
        let id = "r\(UUID().uuidString.prefix(8))"
        guard let data = try? JSONSerialization.data(withJSONObject: ["command": command]),
              (try? data.write(to: bridgeDir.appendingPathComponent("request-\(id).json"))) != nil else {
            return .failure(BridgeRunFailure(message: "could not write the bridge request"))
        }
        bridge.debugSimulateDirectoryChange()
        guard let (start, end) = bridge.debugInFlightMarkers else {
            return .failure(BridgeRunFailure(message: "the bridge never started the command"))
        }
        view.feed(text: (["$ echo \(start); \(command); echo \(end)", start] + output + [end, "$ "])
            .joined(separator: "\r\n"))
        let responseFile = bridgeDir.appendingPathComponent("response-\(id).json")
        for _ in 0..<20 where !FileManager.default.fileExists(atPath: responseFile.path) { bridge.tick() }
        guard let body = try? Data(contentsOf: responseFile),
              let response = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return .failure(BridgeRunFailure(message: "the bridge wrote no response"))
        }
        return .success(BridgeRun(start: start, end: end, response: response))
    }

    /// A fake `claude` that ignores its question and prints `reply`.
    static func writeEvidenceClaude(reply: String, in dir: URL) -> URL? { writeReply(reply, in: dir) }

    private static func test_evidenceRunsThroughTheBridgeAndIsChecked() -> String? {
        let command = "kubectl logs deploy/payments-api -n payments --previous"
        let reply = """
        **Finding:** `payments-api` crash-loops on `sslmode=prefer`.

        ```sre-evidence
        # payments-api refuses its database setting
        [1] \(evidenceQuote)
        [1] this line was never printed by anything
        # A command that never ran
        [9] something SRE Lead made up
        ```
        """
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sre-phase3-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        guard let script = writeReply(reply, in: dir) else { return "could not write the fake reply" }
        SRELead.claudePathOverrideForTests = script.path

        let (host, controller, ids) = makeStartedTestConsole(tabCount: 1)
        _ = host
        guard let tab = ids.first else { return "no tab" }
        defer { controller.debugTearDownSRELead(forTabID: tab) }
        controller.debugSelectTab(tab)
        controller.debugStartSRELead(forTabID: tab)
        guard waitUntil({ controller.debugSRELeadPhase(forTabID: tab) == .ready }),
              let chat = controller.debugSRELeadChat(forTabID: tab),
              let bridge = controller.debugSRELeadBridge(forTabID: tab),
              let bridgeDir = controller.debugSRELeadBridgeDir(forTabID: tab),
              let store = controller.debugSRELeadEvidence(forTabID: tab),
              let view = controller.debugTerminal(forTabID: tab), let terminal = view.terminal else {
            return "SRE Lead never reached .ready with a bridge, a store and a terminal"
        }
        // Settle the exited ssh child's own last write, then fill the screen,
        // so new output lands below the bridge's starting row as it does in
        // a live session.
        _ = waitUntil(timeout: 5) { controller.debugCurrentTerminalOutput()?.contains("[process ended") == true }
        view.feed(text: (1...60).map { "earlier output \($0)" }.joined(separator: "\r\n") + "\r\n")

        // One command through the real bridge. Twenty rows either side of
        // the quote, so 5 and 15 lines of context are different bands.
        let output = ["starting payments-api 2.14.0"] + (1...20).map { "retrying database connection \($0)" }
            + [evidenceQuote] + (1...20).map { "shutting down worker \($0)" } + ["exiting with status 1"]
        let ran = runThroughBridge(command: command, output: output, bridge: bridge, bridgeDir: bridgeDir, view: view)
        guard case .success(let run) = ran else {
            if case .failure(let why) = ran { return why.message }
            return "unreachable"
        }
        let (start, response) = (run.start, run.response)
        guard response["ok"] as? Bool == true, response["evidence"] as? Int == 1 else {
            return "the response was \(response) - want ok with evidence 1"
        }
        guard case .kept(let record) = store.lookup(1), record.command == command,
              record.lines.contains(evidenceQuote), record.startMarker == start else {
            return "the store kept \(store.lookup(1))"
        }
        guard let trail = view.evidenceTrail, trail.pins.map(\.number) == [1] else {
            return "the terminal has pins \(view.evidenceTrail?.pins.map(\.number) ?? [])"
        }

        // The answer: three citations, checked.
        controller.debugAskSRELead(forTabID: tab, question: "Why is payments-api down?")
        guard waitUntil({ chat.debugEvidenceViews.count == 3 }) else {
            return "the answer rendered \(chat.debugEvidenceViews.count) citation rows: \(chat.debugMessageTexts())"
        }
        let rows = chat.debugEvidenceViews
        guard rows.map(\.check) == [.found(line: 21, span: 1), .notFound, .unknownCommand] else {
            return "the quotes checked as \(rows.map(\.check))"
        }
        guard rows[0].debugStatusText.contains("Found"), rows[1].debugStatusText.contains("not found"),
              rows[2].debugStatusText.contains("no command [9]") else {
            return "the rows say \(rows.map(\.debugStatusText))"
        }
        guard rows[0].showButton.isEnabled, rows[1].showButton.isEnabled, !rows[2].showButton.isEnabled else {
            return "Show in terminal is enabled \(rows.map(\.showButton.isEnabled))"
        }

        // The pin sits on the command's (blank) start-marker row, and a click
        // on it points back at the claims citing that command.
        guard let markerRow = TerminalEvidenceAnchors.resolve([start], in: terminal)[start] else {
            return "the start marker is not in the buffer"
        }
        view.scrollTo(row: markerRow - terminal.buffer.totalLinesTrimmed)
        let atMarker = TerminalEvidenceTrail.geometry(of: view, terminal: terminal)
        guard let pinFrame = trail.debugPinFrames[1], let markerRect = atMarker.rect(for: markerRow..<(markerRow + 1)),
              pinFrame.minY >= markerRect.minY - 0.5, pinFrame.maxY <= markerRect.maxY + 0.5,
              pinFrame.minX >= markerRect.minX else {
            return "the pin is at \(String(describing: trail.debugPinFrames[1])), its marker row at \(String(describing: atMarker.rect(for: markerRow..<(markerRow + 1))))"
        }
        guard trail.debugClickPin(1) else { return "a click at the pin's centre did not reach the pin" }
        guard rows[0].isRevealed, rows[1].isRevealed, !rows[2].isRevealed else {
            return "the pin marked rows \(rows.map(\.isRevealed))"
        }
        view.scroll(toPosition: 1)
        let atBottom = TerminalEvidenceTrail.geometry(of: view, terminal: terminal)
        guard atBottom.visible.contains(markerRow) || trail.debugPinFrames[1] == nil else {
            return "the pin stayed up after its row scrolled off screen"
        }

        // Push the command out of sight, then Show brings it back.
        view.feed(text: "\r\n" + (1...80).map { "later output \($0)" }.joined(separator: "\r\n") + "\r\n")
        let bottom = terminal.buffer.yDisp
        rows[0].showButton.performClick(nil)
        guard chat.activeEvidence?.outcome == .inTerminal, rows[0].debugNoteText == SRELeadEvidenceCitationView.showingNote,
              let highlight = trail.highlight, highlight.quote == evidenceQuote else {
            return "Show in terminal left \(String(describing: chat.activeEvidence)), note \(rows[0].debugNoteText ?? "none")"
        }
        let first = terminal.buffer.totalLinesTrimmed + terminal.buffer.yDisp
        guard terminal.buffer.yDisp < bottom,
              let quoteRow = TerminalEvidenceAnchors.resolve([start], in: terminal)[start].map({ $0 + 22 }),
              (first..<(first + terminal.rows)).contains(quoteRow) else {
            return "Show did not scroll the quote on screen (yDisp \(terminal.buffer.yDisp), was \(bottom))"
        }
        let geometry = TerminalEvidenceTrail.geometry(of: view, terminal: terminal)
        guard let focus = trail.debugPaint.focus, focus == geometry.rect(for: quoteRow..<(quoteRow + 1)),
              !trail.debugPaint.dim.isEmpty else {
            return "the overlay tints \(String(describing: trail.debugPaint.focus)), want the quote's row \(String(describing: geometry.rect(for: quoteRow..<(quoteRow + 1))))"
        }
        let fiveLineDim = trail.debugPaint.dim.reduce(0) { $0 + $1.height }

        // 15 lines of context: the band grows (here, to the whole command).
        rows[0].contextButtons[1].performClick(nil)
        guard trail.highlight?.context == 15, rows[0].contextButtons[1].variant == .secondary,
              rows[0].contextButtons[0].variant == .quiet else { return "the context control did not move to 15 lines" }
        guard trail.debugPaint.dim.reduce(0, { $0 + $1.height }) < fiveLineDim else {
            return "15 lines of context dims as much as 5"
        }

        // Back to answer: highlight gone, screen back at the bottom.
        rows[0].backButton.performClick(nil)
        guard trail.highlight == nil, chat.activeEvidence == nil, rows[0].debugNoteText == nil,
              trail.debugPaint.focus == nil, trail.debugPaint.dim.isEmpty else {
            return "Back to answer left the highlight up"
        }
        guard terminal.buffer.yDisp == bottom else {
            return "Back to answer left the screen at \(terminal.buffer.yDisp), it was at \(bottom)"
        }

        // Typing in the terminal ends a Show the same way, without moving it.
        rows[1].showButton.performClick(nil)
        guard trail.highlight != nil else { return "the second Show did nothing" }
        view.pasteCommandLine(Array("k".utf8))
        guard trail.highlight == nil, chat.activeEvidence == nil, rows[1].debugNoteText == nil else {
            return "typing in the terminal did not end Show in terminal"
        }

        // A full-screen program has the screen: the kept copy instead.
        view.feed(text: "\u{1b}[?1049h")
        rows[0].showButton.performClick(nil)
        guard case .excerpt(_, let reason)? = chat.activeEvidence?.outcome,
              reason == TerminalEvidenceUnavailable.fullScreenProgram.reason,
              rows[0].debugExcerptText?.contains(evidenceQuote) == true, trail.highlight == nil else {
            return "with vim up, Show gave \(String(describing: chat.activeEvidence?.outcome))"
        }
        rows[0].backButton.performClick(nil)
        view.feed(text: "\u{1b}[?1049l")

        // Trimmed out of the history: the kept copy, and it says so.
        terminal.changeScrollback(100)
        view.feed(text: (1...300).map { "flood \($0)" }.joined(separator: "\r\n") + "\r\n")
        rows[0].showButton.performClick(nil)
        guard case .excerpt(_, let trimmed)? = chat.activeEvidence?.outcome,
              trimmed == TerminalEvidenceUnavailable.notInHistory.reason,
              rows[0].debugNoteText?.hasPrefix("Saved excerpt.") == true,
              rows[0].debugExcerptText?.contains(evidenceQuote) == true else {
            return "after trimming, Show gave \(String(describing: chat.activeEvidence?.outcome)), note \(rows[0].debugNoteText ?? "none")"
        }
        guard trail.debugPinFrames[1] == nil else { return "a pin stayed up for a command the history lost" }
        rows[0].backButton.performClick(nil)

        // Ending the conversation takes the trail with it.
        controller.debugTearDownSRELead(forTabID: tab)
        guard view.evidenceTrail == nil, view.subviews.allSatisfy({ !($0 is TerminalEvidenceOverlay) }) else {
            return "the pins outlived the conversation"
        }
        return nil
    }

    /// The quote beside its number chip gets the whole width it wraps at,
    /// in the narrowest pane, the default one and a half-point width.
    private static func test_evidenceRowsKeepTheQuoteWholeAtEveryWidth() -> String? {
        let long = "2026-12-18T07:41:09Z FATAL: unsupported sslmode \"prefer\" for host pg-payments.internal"
        let reply = "Here.\n\n```sre-evidence\n# The driver refuses the setting\n[1] \(long)\n```"
        for width in [CGFloat(288), 368, 300.5] {
            let store = SRELeadEvidenceStore()
            store.record(command: "kubectl logs x", output: "noise\n\(long)\nmore", startMarker: "S", endMarker: "E")
            let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 1200))
            let chat = SRELeadChatView(frame: host.bounds)
            chat.evidenceStore = store
            chat.setCardWidth(width)
            host.addSubview(chat)
            NSLayoutConstraint.activate([
                chat.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                chat.topAnchor.constraint(equalTo: host.topAnchor),
                chat.widthAnchor.constraint(equalToConstant: width),
                chat.heightAnchor.constraint(equalToConstant: 1200),
            ])
            chat.append(SRELeadMessage(role: .assistant, text: reply, elapsed: 9))
            host.layoutSubtreeIfNeeded()
            guard let row = chat.debugEvidenceViews.first, row.check == .found(line: 1, span: 1) else {
                return "at \(width)pt the row is missing or unchecked"
            }
            let quote = row.debugQuoteFrame
            guard quote.frame.width + 0.5 >= quote.wrap else {
                return "at \(width)pt the quote is \(quote.frame.width)pt wide but wraps at \(quote.wrap)pt, so it draws cut off"
            }
            guard row.debugChipFrame.maxX <= quote.frame.minX, quote.frame.maxX <= row.bounds.width + 0.5,
                  row.bounds.width <= chat.answerTextWidth + 0.5 else {
                return "at \(width)pt the chip \(row.debugChipFrame) and the quote \(quote.frame) overlap or overflow \(row.bounds.width)pt"
            }
            guard row.showButton.frame.maxX <= row.bounds.width + 0.5 else { return "at \(width)pt Show overflows" }
        }
        return nil
    }
}
#endif
