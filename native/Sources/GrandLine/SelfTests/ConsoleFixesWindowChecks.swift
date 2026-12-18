// Grand Line - native macOS app.
//
// The window half of `fm/grandline-console-fixes`: the Console page's top
// edge and its band (B2), and the caret in both composers (C1), measured from
// real views after a real layout pass in a real off-screen window. Run from
// `PageRedesignsSelfTest`, which already owns an off-screen split shell, so
// this adds no window-backed suite (`NEEDS_SESSION` is at its ceiling).

#if FM_SELFTESTS

import AppKit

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

#endif
