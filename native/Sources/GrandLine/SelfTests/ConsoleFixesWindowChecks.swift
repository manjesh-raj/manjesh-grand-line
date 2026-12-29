// Grand Line - native macOS app.
//
// The window half of `fm/grandline-console-fixes`: the Console page's top
// edge and its band (B2), and the caret in both composers (C1), measured from
// real views after a real layout pass in a real off-screen window. Run from
// `PageRedesignsSelfTest`, which already owns an off-screen split shell, so
// this adds no window-backed suite (`NEEDS_SESSION` is at its ceiling).

#if FM_SELFTESTS

import AppKit
import SwiftTerm

enum ConsoleFixesWindowChecks {

    static func checkConsole(_ shell: MainSplitShellController, _ window: NSWindow, _ scratch: URL, _ ok: inout Bool) {
        let savedTheme = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(savedTheme) }
        checkTheTopEdge(shell, window, &ok)
        checkTheCaretShowsOnFocus(window, &ok)
        checkTheStartPage(shell, &ok)
    }

    // MARK: UX-11 - the start page

    /// With no tab open the main Console shows its start page in the card,
    /// its first tile the new shell; a host page never does.
    private static func checkTheStartPage(_ shell: MainSplitShellController, _ ok: inout Bool) {
        let console = shell.workspace.console
        shell.workspace.navigator.show(.console)
        shell.view.layoutSubtreeIfNeeded()
        guard console.tabs.isEmpty else {
            print("  SKIP UX-11: this fixture's Console has a tab, so it shows no start page")
            return
        }
        check(console.offersStartPage && !console.startPage.isHidden && console.startPage.window != nil,
              "UX-11: an empty Console shows no start page", &ok)
        check(console.startPage.debugTileTitles.first == "New shell on this Mac",
              "UX-11: the start page's first tile is \(console.startPage.debugTileTitles.first ?? "missing")", &ok)
        check(console.startPage.frame.width > 300 && console.startPage.frame.height > 200,
              "UX-11: the start page does not fill the card (\(console.startPage.frame))", &ok)
    }

    // MARK: Item 1 - the dead space

    /// The captain's "unwanted empty space between the top toolbar and the
    /// banner": Console gives up S03's empty 32pt header slot, so its band
    /// sits `bandTop` under the toolbar, and the tab strip starts right
    /// under the band. Every other page keeps the slot.
    private static func checkTheTopEdge(_ shell: MainSplitShellController, _ window: NSWindow, _ ok: inout Bool) {
        print("\n-- item 1: Console's band sits right under the toolbar --")
        shell.workspace.navigator.show(.console)
        settle(shell)
        let console = shell.workspace.console
        let band = console.sessionBand
        guard let reading = PageScaffoldProbe.measure(shell) else { return fail("Console could not be measured", &ok) }
        let header = shell.debugContentPaneHeader
        // Hs-5: the header line is Console's page bar (its chips and its
        // tools), and the band sits `bandTop` under it.
        check(header.debugIsPageBar && header.debugIsEmpty,
              "Console's header line is not its page bar, or it says words (\(header.frame))", &ok)
        let bandTop = window.frame.height - band.convert(NSPoint(x: 0, y: band.isFlipped ? 0 : band.bounds.height), to: nil).y
        let gap = bandTop - reading.bodyTop
        print("   toolbar bottom \(reading.toolbarBottom), page bar to \(reading.bodyTop), band top \(bandTop), gap \(gap)")
        check(abs(gap - ConsoleController.bandTop) < 1,
              "the band starts \(gap)pt under the page bar, want \(ConsoleController.bandTop)", &ok)
        check(band.frame.height == ConsoleSessionBand.height && ConsoleSessionBand.height <= 40,
              "the band is \(band.frame.height)pt tall, want B2's one line", &ok)
        let bandFrame = band.convert(band.bounds, to: console.view)
        let tabFrame = console.tabBar.convert(console.tabBar.bounds, to: console.view)
        let between = console.view.isFlipped ? tabFrame.minY - bandFrame.maxY : bandFrame.minY - tabFrame.maxY
        check(abs(between) < 0.5, "the tab strip starts \(between)pt under the band, want 0", &ok)
        // The fixture can fail: another page still keeps the slot. Not a
        // hero page - since UI-01 of full review 4 they give it up too.
        shell.workspace.navigator.show(.logAnalyzer)
        settle(shell)
        check(!header.isHiddenOrHasHiddenAncestor
                && (abs(header.frame.height - HelmMetrics.pageHeaderLine) < 0.5
                    || (header.debugIsPageBar && abs(header.frame.height - WorkspaceModuleHeader.pageBarHeight) < 0.5)),
              "Log Analyzer lost its header line (\(header.frame)) - only Console and the hero pages give it up", &ok)
        shell.workspace.navigator.show(.console)
        settle(shell)
    }

    private static func settle(_ shell: WorkspaceShellController) {
        shell.view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        shell.view.layoutSubtreeIfNeeded()
    }

    // MARK: Item 3 - the caret

    /// The captain's "clicking into the field never shows the cursor until
    /// the first character is typed". A focused, empty composer has to show
    /// its caret inside the visible text area, in both composers.
    private static func checkTheCaretShowsOnFocus(_ window: NSWindow, _ ok: inout Bool) {
        print("\n-- the composers show a caret as soon as they are focused --")
        guard let host = window.contentView else { return fail("the probe window has no content view", &ok) }
        let composer = ConsoleComposerController()
        defer { composer.shutdown() }
        let pane = SRELeadChatView()
        let compose = composer.debugContentView
        compose.translatesAutoresizingMaskIntoConstraints = true
        pane.translatesAutoresizingMaskIntoConstraints = true
        compose.frame = NSRect(x: 0, y: 0, width: 420, height: 360)
        pane.frame = NSRect(x: 440, y: 0, width: 380, height: 420)
        host.addSubview(compose)
        host.addSubview(pane)
        defer {
            compose.removeFromSuperview()
            pane.removeFromSuperview()
        }
        composer.debugShow(intent: "", phase: .idle, target: "Shell")
        window.makeKey()
        for (name, well) in [("Compose", composer.debugWell), ("SRE Lead", pane.debugWell)] {
            let textView = well.textView
            host.layoutSubtreeIfNeeded()
            let cursor = well.debugCursorView
            check(cursor.isHidden, "\(name): the cursor shows before the field has focus", &ok)
            check(window.makeFirstResponder(textView), "\(name): the field would not take focus", &ok)
            host.layoutSubtreeIfNeeded()
            let visible = textView.visibleRect
            print("   \(name): cursor \(cursor.frame) hidden=\(cursor.isHidden), visible text \(visible), key=\(window.isKeyWindow)")
            check(!cursor.isHidden && cursor.frame.width > 4 && cursor.frame.height > 8,
                  "\(name): a focused, empty field shows no cursor (\(cursor.frame), hidden \(cursor.isHidden))", &ok)
            check(visible.contains(cursor.frame), "\(name): the cursor \(cursor.frame) is outside the visible text \(visible)", &ok)
            check(textView.subviews.last === cursor, "\(name): something draws over the cursor", &ok)
            check(!well.debugPlaceholderLabel.frame.intersects(cursor.frame),
                  "\(name): the placeholder \(well.debugPlaceholderLabel.frame) sits under the cursor \(cursor.frame)", &ok)
            // Typing moves it one cell along, and taking focus away hides it.
            let start = cursor.frame.minX
            textView.insertText("k", replacementRange: textView.selectedRange())
            host.layoutSubtreeIfNeeded()
            check(cursor.frame.minX > start + 4, "\(name): the cursor did not move after a keystroke (\(start) to \(cursor.frame.minX))", &ok)
            window.makeFirstResponder(nil)
            check(cursor.isHidden, "\(name): the cursor stays after focus left", &ok)
            textView.string = ""
        }
    }
}

// MARK: - SRE Lead and the keyboard

// The window half of `fm/grandline-sre-lead-redesign`, phase 1: where the
// keyboard goes between a host page's terminal and its SRE Lead composer. A
// first responder only exists in a window, so these run from
// `PageRedesignsSelfTest`, which already owns an off-screen window, and add
// no window-backed suite (`NEEDS_SESSION` is at its ceiling). The layout half
// runs headless in `SRELeadPerTabSelfTest`.
//
// Each step enters where the captain's own input does: ⌘J as a nil-targeted
// action walking the responder chain from the first responder (what the menu
// item sends), Return and Esc as the composer's own `doCommand(by:)`, and the
// click on the well as a real mouse event through `NSWindow.sendEvent`.

enum SRELeadFocusWindowChecks {

    static func checkFocus(_ shell: MainSplitShellController, _ window: NSWindow, _ scratch: URL, _ ok: inout Bool) {
        print("\n-- SRE Lead: the keyboard goes where the captain expects --")
        guard let host = window.contentView else { return fail("the probe window has no content view", &ok) }
        let wasLocked = AppLockGate.shared.isLocked
        AppLockGate.shared.setLocked(false)
        let previousAutoReconnect = AppSettings.shared.autoReconnect
        AppSettings.shared.autoReconnect = false
        let script = SRELeadPerTabSelfTest.writeFakeClaude()
        SRELead.claudePathOverrideForTests = script.path
        AppDefaults.store.removeObject(forKey: ConsoleController.sreLeadPaneWidthKey)
        defer {
            SRELead.claudePathOverrideForTests = nil
            try? FileManager.default.removeItem(at: script)
            AppSettings.shared.autoReconnect = previousAutoReconnect
            AppLockGate.shared.setLocked(wasLocked)
        }

        let controller = ConsoleController(keyStore: SSHKeyStore(), snippetStore: SnippetStore(), isFirstmateConsole: false)
        controller.view.translatesAutoresizingMaskIntoConstraints = true
        controller.view.frame = NSRect(x: 0, y: 0, width: min(host.bounds.width, 1270), height: min(host.bounds.height, 700))
        host.addSubview(controller.view)
        controller.openSSH(label: "Focus Test Host", args: ["-o", "ConnectTimeout=1", "-o", "BatchMode=yes", "127.0.0.1"],
                           accentHex: nil, keyID: nil, startupSnippetID: nil)
        controller.viewDidAppear()
        controller.view.layoutSubtreeIfNeeded()
        defer {
            for id in controller.debugAllTabIDs() {
                controller.debugTearDownSRELead(forTabID: id)
                controller.debugCloseTab(id: id)
            }
            controller.view.removeFromSuperview()
        }
        window.makeKey()
        guard let tab = controller.debugAllTabIDs().first, let terminal = controller.debugFocusedTerminalView else {
            return fail("the host page opened no tab", &ok)
        }
        let commandJ = #selector(ConsoleController.toggleSRELeadFocus(_:))
        func settle() {
            controller.view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            controller.view.layoutSubtreeIfNeeded()
        }
        func responder() -> String { window.firstResponder.map { String(describing: type(of: $0)) } ?? "nil" }

        // 1. ⌘J from the terminal starts SRE Lead and, once it is ready, the
        //    composer has the keyboard.
        check(window.makeFirstResponder(terminal), "the terminal would not take the keyboard", &ok)
        check(terminal.tryToPerform(commandJ, with: nil), "⌘J from the terminal reaches no console", &ok)
        guard SRELeadPerTabSelfTest.waitUntil({ controller.debugSRELeadPhase(forTabID: tab) == .ready }),
              let chat = controller.debugSRELeadChat(forTabID: tab) else {
            return fail("SRE Lead never became ready after ⌘J", &ok)
        }
        settle()
        let composer = chat.debugComposerTextView
        check(window.firstResponder === composer, "after ⌘J started SRE Lead the keyboard is in \(responder()), not the composer", &ok)

        // 2. An answer gives the keyboard back to the composer. The old code
        //    handed it to the chat view itself, which refuses it, so the
        //    window took it.
        composer.insertText("why are the pods pending", replacementRange: composer.selectedRange())
        composer.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        let answered = SRELeadPerTabSelfTest.waitUntil {
            (controller.debugSRELeadChatTexts(forTabID: tab) ?? []).contains { $0.contains("reply-to: why are the pods pending") }
        }
        settle()
        check(answered, "Return in the composer did not ask SRE Lead", &ok)
        check(window.firstResponder === composer, "after an answer the keyboard is in \(responder()), not the composer", &ok)

        // 3. Esc goes back to the terminal.
        composer.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        check(window.firstResponder === terminal, "Esc in the composer left the keyboard in \(responder())", &ok)

        // 4. An answer that lands while the captain types in the terminal
        //    leaves the keyboard there.
        controller.debugAskSRELead(forTabID: tab, question: "and now")
        let second = SRELeadPerTabSelfTest.waitUntil {
            (controller.debugSRELeadChatTexts(forTabID: tab) ?? []).contains { $0.contains("reply-to: and now") }
        }
        settle()
        check(second, "the second question was never answered", &ok)
        check(window.firstResponder === terminal, "an answer took the keyboard from the terminal (now \(responder()))", &ok)

        // 5. ⌘J trades the keyboard both ways.
        check(terminal.tryToPerform(commandJ, with: nil) && window.firstResponder === composer,
              "⌘J from the terminal left the keyboard in \(responder())", &ok)
        check(composer.tryToPerform(commandJ, with: nil) && window.firstResponder === terminal,
              "⌘J from the composer left the keyboard in \(responder())", &ok)

        // 6. Folding to the rail with the composer focused hands the keyboard
        //    to the terminal, and ⌘J opens the pane out with the composer
        //    focused.
        _ = terminal.tryToPerform(commandJ, with: nil)
        controller.debugSRELeadCollapseButton.performClick(nil)
        settle()
        check(controller.debugSRELeadPaneCollapsed, "the collapse button did not fold the pane", &ok)
        check(window.firstResponder === terminal, "folding the pane left the keyboard in \(responder())", &ok)
        check(terminal.tryToPerform(commandJ, with: nil), "⌘J with the pane folded reaches no console", &ok)
        settle()
        check(!controller.debugSRELeadPaneCollapsed && window.firstResponder === composer,
              "⌘J with the pane folded: collapsed=\(controller.debugSRELeadPaneCollapsed), keyboard in \(responder())", &ok)

        // 7. An answer that lands while the page is hidden behind another
        //    leaves the keyboard alone, even with the keyboard nowhere.
        window.makeFirstResponder(nil)
        controller.view.isHidden = true
        controller.debugAskSRELead(forTabID: tab, question: "while hidden")
        let hiddenAnswer = SRELeadPerTabSelfTest.waitUntil {
            (controller.debugSRELeadChatTexts(forTabID: tab) ?? []).contains { $0.contains("reply-to: while hidden") }
        }
        check(hiddenAnswer, "the question asked while the page was hidden was never answered", &ok)
        check(window.firstResponder !== composer, "an answer gave the keyboard to the composer of a hidden page", &ok)
        controller.view.isHidden = false
        settle()

        // 9. Phase 2: Send to terminal pastes the command and hands the
        //    keyboard to the terminal, so the next Return is the captain's.
        ConsoleController.sreLeadForegroundOverrideForTests = "zsh"
        defer { ConsoleController.sreLeadForegroundOverrideForTests = nil }
        controller.debugAskSRELead(forTabID: tab, question: "check `kubectl get pods -n payments`")
        let commandAnswer = SRELeadPerTabSelfTest.waitUntil {
            chat.debugCommandBlocks.contains { $0.content.command == "kubectl get pods -n payments" }
        }
        settle()
        check(commandAnswer, "an answer with an inline kubectl command rendered no command block", &ok)
        if let block = chat.debugCommandBlocks.last(where: { $0.content.command == "kubectl get pods -n payments" }),
           let pastingInto = terminal as? CockpitTerminalView {
            window.makeFirstResponder(composer)
            block.refreshSendState()
            block.sendButton.performClick(nil)
            check(window.firstResponder === terminal, "Send to terminal left the keyboard in \(responder())", &ok)
            check(pastingInto.debugPastedCommandLines.last == Array("kubectl get pods -n payments".utf8),
                  "Send to terminal pasted \(pastingInto.debugPastedCommandLines.last.map { String(decoding: $0, as: UTF8.self) } ?? "nothing")", &ok)
        }

        // 8. A real click on the well's padding, outside the text view, puts
        //    the keyboard in the composer.
        window.makeFirstResponder(terminal)
        let well = chat.debugWell
        let inWell = NSPoint(x: well.bounds.minX + 4, y: well.bounds.midY)
        let textFrame = composer.convert(composer.bounds, to: well)
        check(!textFrame.contains(inWell), "the click point \(inWell) is inside the text view \(textFrame), so it proves nothing", &ok)
        let inWindow = well.convert(inWell, to: nil)
        guard window.isKeyWindow else {
            print("  SKIP the click check: the probe window is not key, so AppKit would spend the click on activation")
            return
        }
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: kind, location: inWindow, modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil,
                                              eventNumber: 0, clickCount: 1, pressure: 1) {
                window.sendEvent(event)
            }
        }
        check(window.firstResponder === composer, "a click on the well's padding left the keyboard in \(responder())", &ok)
    }
}

// MARK: - SRELeadEvidenceWindowChecks
//
// Phase 3 of the SRE Lead redesign (`fm/grandline-sre-lead-phase3`): what
// the evidence trail paints, read back from a real terminal draw, at 1x (a
// GitHub runner) and at 2x (every dev Mac here). Run by
// `FM_RUN_PAGE_REDESIGNS_TESTS`, so no new window-backed suite.
//
// The headless cases in `SRELeadPerTabSelfTest+Evidence.swift` prove the row
// arithmetic. Only a draw can prove the arithmetic matches where SwiftTerm
// really puts a row, and that a marker row really paints nothing:
//
// - the two marker rows draw no ink, while a decoy row of the same shape
//   (one hex digit short, so not a marker) does;
// - the typed command line still draws;
// - the pin sits on its marker row, and a real click through the window
//   (`NSWindow.sendEvent`, gotcha (20)) reaches it;
// - after Show in terminal, the quote's ink lies inside the focus band and
//   nowhere just outside it.
//
// "Ink" is a pixel far from its own pixel row's commonest colour, so a dim
// or a focus tint behind the text does not read as text.

enum SRELeadEvidenceWindowChecks {

    static func checkEvidence(_ shell: MainSplitShellController, _ window: NSWindow, _ scratch: URL, _ ok: inout Bool) {
        print("\n-- SRE Lead: the evidence trail paints where the rows are, at 1x and 2x --")
        // Every suite runs on the main thread; the trail is main-actor.
        MainActor.assumeIsolated {
            for scale in [CGFloat(1), 2] {
                checkEvidence(atScale: scale, scratch: scratch, &ok)
            }
        }
    }

    private static let decoy = "SRE_LEAD_START_" + String(repeating: "A", count: 31)

    @MainActor
    private static func checkEvidence(atScale scale: CGFloat, scratch: URL, _ ok: inout Bool) {
        let wasLocked = AppLockGate.shared.isLocked
        AppLockGate.shared.setLocked(false)
        let previousAutoReconnect = AppSettings.shared.autoReconnect
        AppSettings.shared.autoReconnect = false
        let dir = scratch.appendingPathComponent("evidence-\(Int(scale))x", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let quote = SRELeadPerTabSelfTest.evidenceQuote
        let reply = "Found it.\n\n```sre-evidence\n# The driver refuses the setting\n[1] \(quote)\n```"
        guard let claude = SRELeadPerTabSelfTest.writeEvidenceClaude(reply: reply, in: dir) else {
            return fail("\(Int(scale))x: could not write the fake claude", &ok)
        }
        SRELead.claudePathOverrideForTests = claude.path
        let window = PageRedesignsSelfTest.probeWindow(width: 1100, height: 640, backingScale: scale)
        window.orderFront(nil)
        let controller = ConsoleController(keyStore: SSHKeyStore(), snippetStore: SnippetStore(), isFirstmateConsole: false)
        defer {
            for id in controller.debugAllTabIDs() {
                controller.debugTearDownSRELead(forTabID: id)
                controller.debugCloseTab(id: id)
            }
            controller.view.removeFromSuperview()
            window.orderOut(nil)
            window.close()
            SRELead.claudePathOverrideForTests = nil
            try? FileManager.default.removeItem(at: dir)
            AppSettings.shared.autoReconnect = previousAutoReconnect
            AppLockGate.shared.setLocked(wasLocked)
        }
        guard let host = window.contentView, window.backingScaleFactor == scale else {
            return fail("fixture: the probe window is not at \(scale)x (\(window.backingScaleFactor))", &ok)
        }
        controller.view.translatesAutoresizingMaskIntoConstraints = true
        controller.view.frame = host.bounds
        host.addSubview(controller.view)
        controller.openSSH(label: "Evidence Test Host", args: ["-o", "ConnectTimeout=1", "-o", "BatchMode=yes", "127.0.0.1"],
                           accentHex: nil, keyID: nil, startupSnippetID: nil)
        controller.viewDidAppear()
        controller.view.layoutSubtreeIfNeeded()
        let label = "\(Int(scale))x"
        guard let tab = controller.debugAllTabIDs().first else { return fail("\(label): no tab", &ok) }
        controller.debugSelectTab(tab)
        controller.debugStartSRELead(forTabID: tab)
        guard SRELeadPerTabSelfTest.waitUntil({ controller.debugSRELeadPhase(forTabID: tab) == .ready }),
              let chat = controller.debugSRELeadChat(forTabID: tab),
              let bridge = controller.debugSRELeadBridge(forTabID: tab),
              let bridgeDir = controller.debugSRELeadBridgeDir(forTabID: tab),
              let view = controller.debugTerminal(forTabID: tab), let terminal = view.terminal else {
            return fail("\(label): SRE Lead never reached .ready", &ok)
        }
        _ = SRELeadPerTabSelfTest.waitUntil(timeout: 5) {
            controller.debugCurrentTerminalOutput()?.contains("[process ended") == true
        }
        view.feed(text: decoy + "\r\n")
        let command = "kubectl logs deploy/payments-api -n payments --previous"
        let output = ["starting payments-api 2.14.0", "", quote, "", "exiting with status 1"]
        let ran = SRELeadPerTabSelfTest.runThroughBridge(command: command, output: output, bridge: bridge,
                                                         bridgeDir: bridgeDir, view: view)
        guard case .success(let run) = ran else {
            if case .failure(let why) = ran { return fail("\(label): \(why.message)", &ok) }
            return
        }
        controller.view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        guard let trail = view.evidenceTrail else { return fail("\(label): the terminal has no evidence trail", &ok) }
        trail.refresh()

        let found = TerminalEvidenceAnchors.resolve([run.start, run.end, decoy], in: terminal)
        guard let startRow = found[run.start], let endRow = found[run.end], let decoyRow = found[decoy] else {
            return fail("\(label): the fixture rows were not found: \(found)", &ok)
        }
        let geometry = TerminalEvidenceTrail.geometry(of: view, terminal: terminal)
        guard let startRect = geometry.rect(for: startRow..<(startRow + 1)),
              let endRect = geometry.rect(for: endRow..<(endRow + 1)),
              let decoyRect = geometry.rect(for: decoyRow..<(decoyRow + 1)),
              let commandRect = geometry.rect(for: (startRow - 1)..<startRow),
              let pin = trail.debugPinFrames[1] else {
            return fail("\(label): a fixture row is off screen, or the pin is missing", &ok)
        }
        guard let rep = capture(view) else { return fail("\(label): the terminal did not render", &ok) }
        let textX = (pin.maxX + 4)..<(view.bounds.width * 0.6)
        // The fixture's own discriminating power first.
        guard inkRows(rep, view: view, rect: decoyRect, x: textX) > 0, inkRows(rep, view: view, rect: commandRect, x: textX) > 0
        else { return fail("\(label): fixture - the decoy or the typed command draws no ink, so a blank marker row proves nothing", &ok) }
        check(inkRows(rep, view: view, rect: startRect, x: textX) == 0,
              "\(label): the start marker row draws ink - the marker is visible", &ok)
        check(inkRows(rep, view: view, rect: endRect, x: 0..<(view.bounds.width * 0.6)) == 0,
              "\(label): the end marker row draws ink - the marker is visible", &ok)

        // The pin sits on its own (blank) marker row.
        check(pin.minY >= startRect.minY - 0.5 && pin.maxY <= startRect.maxY + 0.5,
              "\(label): the pin \(pin) is not inside its marker row \(startRect)", &ok)
        check(inkRows(rep, view: view, rect: startRect, x: pin.minX..<pin.maxX) > 0,
              "\(label): the pin draws nothing", &ok)

        // FA-O-04: VoiceOver finds the pin from the terminal, reads which
        // command it marks, and does not read its number a second time.
        if let pinView = trail.debugPins[1] {
            func reachable(_ element: Any, _ depth: Int) -> Bool {
                if (element as AnyObject) === pinView { return true }
                guard depth < 6, let node = element as? NSAccessibilityProtocol else { return false }
                return (node.accessibilityChildren() ?? []).contains { reachable($0, depth + 1) }
            }
            let spoken: String = pinView.accessibilityLabel() ?? ""
            check(spoken == "SRE Lead evidence 1: \(command)",
                  "\(label): VoiceOver reads the pin as \"\(spoken)\", not its number and its command", &ok)
            let inside = (pinView.accessibilityChildren() ?? []).map { String(describing: type(of: $0)) }
            check(inside.isEmpty, "\(label): the pin's number is read again as a child of its own: \(inside)", &ok)
            check(reachable(view, 0), "\(label): VoiceOver cannot reach the pin from the terminal", &ok)
        } else {
            fail("\(label): the pin view is missing", &ok)
        }

        // The answer, then a real click on the pin through the window.
        controller.debugAskSRELead(forTabID: tab, question: "Why is payments-api down?")
        guard SRELeadPerTabSelfTest.waitUntil({ chat.debugEvidenceViews.count == 1 }),
              let row = chat.debugEvidenceViews.first else {
            return fail("\(label): the answer rendered no citation row", &ok)
        }
        controller.view.layoutSubtreeIfNeeded()
        trail.refresh()
        if let pinNow = trail.debugPinFrames[1] {
            let point = view.convert(NSPoint(x: pinNow.midX, y: pinNow.midY), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                  clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                    window.sendEvent(event)
                }
            }
            check(row.isRevealed, "\(label): a real click on the pin did not reach it", &ok)
        } else {
            fail("\(label): the pin went away when the answer arrived", &ok)
        }

        // Show in terminal: the quote's ink lies in the focus band.
        row.showButton.performClick(nil)
        controller.view.layoutSubtreeIfNeeded()
        guard let focus = trail.debugPaint.focus, let shown = capture(view) else {
            return fail("\(label): Show in terminal painted no focus band", &ok)
        }
        let cell = geometry.cellHeight
        // The fixture leaves one blank row either side of the quote, so the
        // band plus one row each way must hold the quote's ink and no other.
        let around = NSRect(x: focus.minX, y: focus.minY - cell, width: focus.width, height: focus.height + cell * 2)
        let pixel = 1 / scale
        let inside = inkRows(shown, view: view, rect: focus.insetBy(dx: 0, dy: -pixel), x: textX)
        let total = inkRows(shown, view: view, rect: around, x: textX)
        check(inside > 0, "\(label): the focus band \(focus) holds no ink - it is not on the quote's row", &ok)
        check(inside == total, "\(label): \(total - inside) rows of ink sit just outside the focus band \(focus)", &ok)
        if let scroller = view.subviews.first(where: { $0 is NSScroller && !$0.isHidden }) {
            check(focus.maxX <= scroller.frame.minX + 0.5,
                  "\(label): the band \(focus) paints over the scroller's track at \(scroller.frame.minX)", &ok)
        }
        row.backButton.performClick(nil)
    }


    // MARK: Phase 4: the incident card

    /// The card paints what its layout says, at 1x and 2x and at a whole
    /// and a half-point pane width: the verdict dot in the severity's
    /// colour, every number circle in the accent, and each section kicker
    /// whole beside its note.
    static func checkIncidentCard(_ shell: MainSplitShellController, _ window: NSWindow, _ scratch: URL, _ ok: inout Bool) {
        print("\n-- SRE Lead: the incident card paints its verdict, numbers and kickers, at 1x and 2x --")
        MainActor.assumeIsolated {
            for scale in [CGFloat(1), 2] {
                for width in [CGFloat(288), 300.5] {
                    checkIncidentCard(scale: scale, width: width, &ok)
                }
            }
        }
    }

    @MainActor
    private static func checkIncidentCard(scale: CGFloat, width: CGFloat, _ ok: inout Bool) {
        let label = "\(Int(scale))x \(width)pt"
        let theme = ThemeManager.shared.theme
        let store = SRELeadEvidenceStore()
        store.record(command: "kubectl get ns", output: "default", startMarker: "S0", endMarker: "E0")
        store.record(command: "kubectl get pods -n payments -l app=payments-api", output: SRELeadPerTabSelfTest.incidentPodLine,
                     startMarker: "S1", endMarker: "E1", startedAt: Date(), duration: 0.9)
        store.record(command: "kubectl logs deploy/payments-api -n payments --previous",
                     output: SRELeadPerTabSelfTest.evidenceQuote, startMarker: "S2", endMarker: "E2",
                     startedAt: Date(), duration: 1.4)
        let window = PageRedesignsSelfTest.probeWindow(width: width, height: 2600, backingScale: scale)
        window.orderFront(nil)
        defer {
            window.orderOut(nil)
            window.close()
        }
        guard let host = window.contentView, window.backingScaleFactor == scale else {
            return fail("\(label): fixture - the probe window is not at \(scale)x", &ok)
        }
        let chat = SRELeadChatView(frame: host.bounds)
        chat.applyTheme(theme)
        chat.evidenceStore = store
        chat.translatesAutoresizingMaskIntoConstraints = true
        chat.frame = host.bounds
        host.addSubview(chat)
        chat.setCardWidth(width)
        var answer = SRELeadMessage(role: .assistant, text: SRELeadPerTabSelfTest.incidentReply(firstCall: 2), elapsed: 18)
        answer.commandNumbers = [2, 3]
        chat.append(answer)
        chat.debugFolds.values.forEach { $0.toggle.performClick(nil) }
        host.layoutSubtreeIfNeeded()
        guard let rep = capture(chat) else { return fail("\(label): the chat did not render", &ok) }

        // The verdict dot is the critical colour, compared in the rep's space.
        let dots = chat.debugViews(of: NSView.self).filter {
            $0.identifier?.rawValue == SRELeadChatView.verdictDotIdentifier
        }
        guard let dot = dots.first, dots.count == 1 else { return fail("\(label): \(dots.count) verdict dots", &ok) }
        let critical = HelmTheme.nsColor(SRELeadVerdict.Severity.critical.tint.hex(in: theme))
        check(paints(rep, view: chat, at: dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: chat),
                     critical), "\(label): the verdict dot is not the critical colour", &ok)

        // Every number circle is filled with the accent (sampled at the top
        // of the circle, clear of its digit).
        let accent = HelmTheme.nsColor(theme.accentHex)
        let circles = chat.debugViews(of: SRELeadNumberCircle.self)
        check(circles.count == 7, "\(label): \(circles.count) number circles, want 7", &ok)
        for circle in circles {
            let top = NSPoint(x: circle.bounds.midX, y: circle.isFlipped ? 2.5 : circle.bounds.height - 2.5)
            check(paints(rep, view: chat, at: circle.convert(top, to: chat), accent),
                  "\(label): number circle \(circle.debugText) is not filled with the accent", &ok)
        }

        // "EVIDENCE" draws whole: ink reaches its last letter, and the note
        // starts after it.
        let labels = chat.debugViews(of: NSTextField.self)
        guard let kicker = labels.first(where: { $0.stringValue == SRELeadChatView.evidenceKicker.uppercased() }),
              let note = labels.first(where: { $0.stringValue == SRELeadChatView.evidenceNote }) else {
            return fail("\(label): the evidence header is missing", &ok)
        }
        let kickerRect = kicker.convert(kicker.bounds, to: chat)
        let noteRect = note.convert(note.bounds, to: chat)
        let need = ceil(kicker.attributedStringValue.size().width)
        let lastLetter = (kickerRect.minX + 2 + need - 6)..<(kickerRect.minX + 2 + need)
        check(kickerRect.width - 4 >= need - 0.5, "\(label): the kicker is \(kickerRect.width)pt for \(need)pt of text", &ok)
        check(inkRows(rep, view: chat, rect: kickerRect, x: lastLetter) > 0,
              "\(label): the kicker's last letter draws no ink - it is clipped", &ok)
        check(noteRect.minX >= kickerRect.maxX - 0.5, "\(label): the note \(noteRect) overlaps the kicker \(kickerRect)", &ok)
    }

    /// Whether the pixel under `point` (chat points) is `expected`, within
    /// 8-bit quantisation and a little blending, in the rep's own space.
    private static func paints(_ rep: NSBitmapImageRep, view: NSView, at point: NSPoint, _ expected: NSColor) -> Bool {
        let sx = CGFloat(rep.pixelsWide) / view.bounds.width
        let sy = CGFloat(rep.pixelsHigh) / view.bounds.height
        let top = view.isFlipped ? point.y : view.bounds.height - point.y
        guard let sample = rep.colorAt(x: Int(point.x * sx), y: Int(top * sy)),
              let want = expected.usingColorSpace(rep.colorSpace) else { return false }
        let distance = abs(sample.redComponent - want.redComponent) + abs(sample.greenComponent - want.greenComponent)
            + abs(sample.blueComponent - want.blueComponent)
        return distance < 0.12
    }

    // MARK: Pixels

    private static func capture(_ view: NSView) -> NSBitmapImageRep? {
        var result: NSBitmapImageRep?
        autoreleasepool {
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                result = rep
            }
        }
        return result
    }

    /// How many pixel rows inside `rect` (view points, unflipped) carry ink:
    /// a pixel far from that pixel row's commonest colour, in the rep's raw
    /// components (AGENTS.md: never convert a sample).
    private static func inkRows(_ rep: NSBitmapImageRep, view: NSView, rect: NSRect, x: Range<CGFloat>) -> Int {
        let sx = CGFloat(rep.pixelsWide) / view.bounds.width
        let sy = CGFloat(rep.pixelsHigh) / view.bounds.height
        let flipped = view.isFlipped
        let top = flipped ? rect.minY : view.bounds.height - rect.maxY
        let firstRow = max(0, Int((top * sy).rounded()))
        let lastRow = min(rep.pixelsHigh, Int(((top + rect.height) * sy).rounded()))
        let firstColumn = max(0, Int((x.lowerBound * sx).rounded()))
        let lastColumn = min(rep.pixelsWide, Int((x.upperBound * sx).rounded()))
        guard firstRow < lastRow, firstColumn < lastColumn else { return 0 }
        var count = 0
        for py in firstRow..<lastRow {
            var tally: [UInt32: Int] = [:]
            var samples: [(CGFloat, CGFloat, CGFloat)] = []
            samples.reserveCapacity(lastColumn - firstColumn)
            for px in firstColumn..<lastColumn {
                guard let c = rep.colorAt(x: px, y: py) else { continue }
                let rgb = (c.redComponent, c.greenComponent, c.blueComponent)
                samples.append(rgb)
                let key = UInt32(rgb.0 * 255) << 16 | UInt32(rgb.1 * 255) << 8 | UInt32(rgb.2 * 255)
                tally[key, default: 0] += 1
            }
            guard let mode = tally.max(by: { $0.value < $1.value })?.key else { continue }
            let base = (CGFloat(mode >> 16 & 0xFF) / 255, CGFloat(mode >> 8 & 0xFF) / 255, CGFloat(mode & 0xFF) / 255)
            let inked = samples.contains { abs($0.0 - base.0) + abs($0.1 - base.1) + abs($0.2 - base.2) > 0.25 }
            if inked { count += 1 }
        }
        return count
    }
}

#endif
