// Grand Line - native macOS app.
//
// Permanent integration self-test for `fm/grandline-sre-lead-per-tab`: each
// `.ssh` tab inside one dedicated host page now holds its own independent
// SRE Lead investigation (`TabModel.sreLead`), instead of every tab sharing
// one page-level session pinned to whichever tab connected first - see
// `SRELeadTabState.swift`'s header and
// `data/grandline-sre-lead-per-tab/design-reference.html` for the design.
//
// This drives the *real* `ConsoleController` - the actual `startSRELead(for:)`/
// `handleSRELeadSubmit(_:in:)`/`tearDownSRELead(for:)`/`closeTab`/`select`
// methods, not reimplementations of them - through a real multi-tab host
// page, exactly the way `BlockViewRestartIntegrationSelfTest.swift` drives
// the real restart machinery for the same reason. No live SSH bastion or
// kubectl cluster is needed: the ssh subprocess itself is allowed to fail (a
// `ConnectTimeout=1` dial to `127.0.0.1`, nothing listens there in this
// environment) since starting/using SRE Lead never depends on the tab's ssh
// connection actually succeeding, only on its `Terminal`/chat existing. The
// `claude -p` calls are real `Process` invocations against a disposable fake
// script (`SRELead.claudePathOverrideForTests`), never the real `claude` CLI
// or a real network call - same convention as `SRELeadPostmortemSelfTest.swift`/
// `DictationCleanupSelfTest.swift`.
//
// Run with:
//   swift build && FM_RUN_SRE_LEAD_PER_TAB_TESTS=1 .build/debug/GrandLine; echo $?

// GL-27: compiled into debug builds only.
//
// The 51 self-test suites are ~10,500 lines of test code, fault-injection
// seams and fixture data that used to be linked into the binary the captain
// actually runs. `FM_SELFTESTS` is defined by `Package.swift` for the debug
// configuration only, so `swift build` (and therefore CI and
// `Scripts/run-all-tests.sh`) still has every suite, while
// `swift build -c release` - what `native/build_native_app.sh` assembles the
// shipped `.app` from - has none of it.
//
// Do not remove this guard when editing a suite: `Phase3PolishSelfTest`
// asserts that every file in this directory carries it.
#if FM_SELFTESTS

import AppKit
import SwiftTerm

enum SRELeadPerTabSelfTest {

    static func run() -> Bool {
        // Audit #2 §5.1: `AppLockGate` starts *locked* (the app does), and a
        // console page now defers everything privileged it does on appearing -
        // including starting its tabs' processes. `makeStartedTestConsole`
        // below starts its tabs through the real `viewDidAppear` path, so
        // without this the ssh children never run, never exit, and
        // `test_scrollbackSurvivesSRELeadToggle`'s settle loop times out
        // waiting for a `processEndedMarker` that can never arrive.
        //
        // Every case here asks what an *unlocked* app does, so the harness
        // says so once. The locked half is `FM_RUN_AUDIT2_SECURITY_LOCK_TESTS`.
        let wasLocked = AppLockGate.shared.isLocked
        AppLockGate.shared.setLocked(false)
        defer { AppLockGate.shared.setLocked(wasLocked) }

        let cases: [(String, () -> String?)] = [
            ("independentPhasesAndNoChatCrossTalk", test_independentPhasesAndNoChatCrossTalk),
            ("tabSwitchRebindsPaneToCurrentTab", test_tabSwitchRebindsPaneToCurrentTab),
            ("fifthTabStartsSixthIsRefused", test_fifthTabStartsSixthIsRefused),
            ("closingATabOnlyTearsDownItsOwnSession", test_closingATabOnlyTearsDownItsOwnSession),
            ("scrollbackSurvivesSRELeadToggle", test_scrollbackSurvivesSRELeadToggle),
            ("aTurnShowsWorkingAndStopEndsIt", test_aTurnShowsWorkingAndStopEndsIt),
            ("anErrorOffersTryAgainWhichAsksAgain", test_anErrorOffersTryAgainWhichAsksAgain),
            ("commandBlocksCopyAndSendIntoTheTab", test_commandBlocksCopyAndSendIntoTheTab),
            ("commandBlocksKeepTitlesAndTheFootWhole", test_commandBlocksKeepTitlesAndTheFootWhole),
        ] + paneLayoutCases + evidenceCases
        var failures = 0
        for (name, testCase) in cases {
            SRELead.claudePathOverrideForTests = nil
            if let failure = testCase() {
                print("FAIL \(name): \(failure)")
                failures += 1
            } else {
                print("PASS \(name)")
            }
        }
        SRELead.claudePathOverrideForTests = nil
        print(failures == 0 ? "SRELeadPerTabSelfTest: all \(cases.count) cases passed" : "SRELeadPerTabSelfTest: \(failures)/\(cases.count) cases FAILED")
        return failures == 0
    }

    // MARK: Helpers

    /// A real, non-Firstmate `ConsoleController` (a dedicated host page)
    /// hosted in a plain view with no window (R5-PROC-03), with `tabCount` real `.ssh` tabs opened
    /// and started via the real `openSSH`/`viewDidAppear` path - mirrors
    /// `BlockViewRestartIntegrationSelfTest.makeStartedTestConsole()`.
    static func makeStartedTestConsole(tabCount: Int) -> (host: NSView, controller: ConsoleController, tabIDs: [UUID]) {
        let controller = ConsoleController(keyStore: SSHKeyStore(), snippetStore: SnippetStore(), isFirstmateConsole: false)
        // R5-PROC-03 of review #5: no window. Every check here reads model,
        // control or string state, and none of it changes with one, so this
        // suite runs in CI's headless lane.
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        controller.view.frame = host.bounds
        host.addSubview(controller.view)
        controller.view.layoutSubtreeIfNeeded()

        for i in 0..<tabCount {
            controller.openSSH(
                label: "Per-Tab Test Host \(i + 1)",
                args: ["-o", "ConnectTimeout=1", "-o", "BatchMode=yes", "127.0.0.1"],
                accentHex: nil, keyID: nil, startupSnippetID: nil
            )
        }
        controller.viewDidAppear()
        controller.view.layoutSubtreeIfNeeded()
        return (host, controller, controller.debugAllTabIDs())
    }

    /// The literal text `ConsoleController.processTerminated` feeds into a
    /// tab's terminal when its child exits, and - with auto-reconnect off -
    /// the last write anything makes to that buffer. Used as the settle
    /// signal by `test_scrollbackSurvivesSRELeadToggle`; if this ever stops
    /// matching that method, the settle times out with a message naming it
    /// rather than silently going back to guessing.
    private static let processEndedMarker = "[process ended"

    /// A fake `claude -p ... --output-format json` stand-in: echoes the
    /// question it was asked (read from stdin, where `ClaudeOneShot` sends the
    /// prompt) back inside `result`, so two tabs asking different questions produce
    /// distinguishable replies without needing a real model or cluster.
    static func writeFakeClaude() -> URL {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("fake-claude-per-tab-\(UUID().uuidString).sh")
        let script = """
        #!/bin/sh
        Q=$(cat)
        printf '{"result": "reply-to: %s", "is_error": false, "session_id": "fake-session-%s"}' "$Q" "$Q"
        """
        try? script.write(to: path, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path.path)
        return path
    }

    /// Pumps the main run loop (this self-test runs before `NSApplication.run()`
    /// starts, so a semaphore wait would deadlock against the very
    /// `DispatchQueue.main.async` callback being waited on - same rationale
    /// as `SRELeadPostmortemSelfTest.runGenerateSync`) until `condition` is
    /// true or `timeout` elapses.
    @discardableResult
    static func waitUntil(timeout: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        return condition()
    }

    /// A fake `claude` that writes the question it was asked to `log` (one
    /// line per call) and then either sleeps for `sleep` seconds or exits 1
    /// with a message on stderr.
    private static func writeScriptedClaude(log: URL, sleep: Int?, fail: Bool) -> URL {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("fake-claude-sre2-\(UUID().uuidString).sh")
        var script = "#!/bin/sh\nQ=$(cat)\necho \"$Q\" >> '\(log.path)'\n"
        if let sleep { script += "sleep \(sleep)\n" }
        if fail {
            script += "echo 'the cluster is unreachable' >&2\nexit 1\n"
        } else {
            script += "printf '{\"result\": \"reply-to: %s\", \"is_error\": false, \"session_id\": \"s\"}' \"$Q\"\n"
        }
        try? script.write(to: path, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path.path)
        return path
    }

    // MARK: Cases

    /// Sre-2 (`fm/grandline-popover-redesign`): while a turn runs the header
    /// says Working, the chat shows its working card and the send button is
    /// Stop. Stop ends the turn: the pill is Ready again, the thread says the
    /// turn was stopped (a status line, never an error card), the composer
    /// takes input again, and nothing the stopped turn might still say lands.
    private static func test_aTurnShowsWorkingAndStopEndsIt() -> String? {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("sre2-log-\(UUID().uuidString).txt")
        let script = writeScriptedClaude(log: log, sleep: 20, fail: false)
        defer { try? FileManager.default.removeItem(at: script); try? FileManager.default.removeItem(at: log) }
        SRELead.claudePathOverrideForTests = script.path
        let (host, controller, ids) = makeStartedTestConsole(tabCount: 1)
        _ = host
        guard let tab = ids.first else { return "no tab" }
        controller.debugSelectTab(tab)
        controller.debugStartSRELead(forTabID: tab)
        guard waitUntil({ controller.debugSRELeadPhase(forTabID: tab) == .ready }),
              let chat = controller.debugSRELeadChat(forTabID: tab) else { return "SRE Lead never reached .ready" }
        guard controller.debugSRELeadStatusText == "READY" else {
            return "before a turn the pill reads \(controller.debugSRELeadStatusText ?? "nothing"), want READY"
        }
        guard controller.debugSRELeadHeroSubtitle.hasSuffix("read-only kubectl") else {
            return "the header's second line reads \(controller.debugSRELeadHeroSubtitle)"
        }
        controller.debugAskSRELead(forTabID: tab, question: "Why is checkout-api restarting?")
        guard controller.debugSRELeadStatusText == "WORKING" else {
            return "during a turn the pill reads \(controller.debugSRELeadStatusText ?? "nothing"), want WORKING"
        }
        guard chat.debugIsWorking, chat.debugSendSymbol == "stop.fill", chat.debugSendEnabled else {
            return "during a turn: working card \(chat.debugIsWorking), send symbol \(chat.debugSendSymbol ?? "none"), enabled \(chat.debugSendEnabled)"
        }
        chat.debugClickSend()
        guard controller.debugSRELeadStatusText == "READY" else {
            return "after Stop the pill reads \(controller.debugSRELeadStatusText ?? "nothing"), want READY"
        }
        let texts = chat.debugMessageTexts()
        guard !chat.debugIsWorking, texts.last?.hasPrefix("Stopped") == true else {
            return "after Stop: working card \(chat.debugIsWorking), transcript \(texts)"
        }
        guard chat.debugRetryButtons.isEmpty else { return "Stop rendered an error card with Try again: \(texts)" }
        chat.debugSetComposerText("again")
        guard chat.debugSendEnabled, chat.debugSendSymbol == "arrow.up" else {
            return "after Stop the composer does not take a question (send \(chat.debugSendSymbol ?? "none"), enabled \(chat.debugSendEnabled))"
        }
        return nil
    }

    /// Sre-2: a failed turn is an error card with Try again, and Try again
    /// asks the same question again - one more `claude` call - without a
    /// second copy of the question in the thread.
    private static func test_anErrorOffersTryAgainWhichAsksAgain() -> String? {
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("sre2-log-\(UUID().uuidString).txt")
        let script = writeScriptedClaude(log: log, sleep: nil, fail: true)
        defer { try? FileManager.default.removeItem(at: script); try? FileManager.default.removeItem(at: log) }
        SRELead.claudePathOverrideForTests = script.path
        let (host, controller, ids) = makeStartedTestConsole(tabCount: 1)
        _ = host
        guard let tab = ids.first else { return "no tab" }
        controller.debugSelectTab(tab)
        controller.debugStartSRELead(forTabID: tab)
        guard waitUntil({ controller.debugSRELeadPhase(forTabID: tab) == .ready }),
              let chat = controller.debugSRELeadChat(forTabID: tab) else { return "SRE Lead never reached .ready" }
        let question = "QUESTIONTOREPEAT"
        controller.debugAskSRELead(forTabID: tab, question: question)
        guard waitUntil({ !chat.debugRetryButtons.isEmpty }) else {
            return "the failed turn shows no Try again: \(chat.debugMessageTexts())"
        }
        chat.debugRetryButtons.last?.performClick(nil)
        guard waitUntil({ chat.debugRetryButtons.count == 2 }) else {
            return "Try again did not run a second turn: \(chat.debugMessageTexts())"
        }
        let asked = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").components(separatedBy: "\n")
            .filter { $0.contains(question) }
        guard asked.count == 2 else { return "claude was asked the question \(asked.count) time(s), want 2" }
        let shown = chat.debugMessageTexts().filter { $0 == question }
        guard shown.count == 1 else { return "the question is in the thread \(shown.count) times, want once" }
        return nil
    }

    /// Phase 2 (`fm/grandline-sre-lead-phase2`): an answer's steps render as
    /// command blocks through the real controller. Copy copies exactly one
    /// command and Copy all every command, one per line. Send to terminal is
    /// disabled with no shell and while a turn runs, and with a shell it
    /// pastes one line with no Return into the tab and says so. Every action
    /// goes through the real button, and the hover refresh through the real
    /// `mouseEntered`.
    private static func test_commandBlocksCopyAndSendIntoTheTab() -> String? {
        let rollback = "kubectl rollout undo deployment/payments-api -n payments --to-revision=41"
        let pods = "kubectl get pods -n payments"
        let reply = """
        **Finding:** `payments-api` crash-loops on `sslmode=prefer` after the 2.14.0 upgrade.

        **Recommended next action:** roll back to revision 41.

        ```sre-steps
        # See the crash loop
        \(pods)
        # Roll back to revision 41
        \(rollback)
        ```
        """
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sre-phase2-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let replyFile = dir.appendingPathComponent("reply.json")
        guard let json = try? JSONSerialization.data(withJSONObject: ["result": reply, "is_error": false, "session_id": "s"]),
              (try? json.write(to: replyFile)) != nil else { return "could not write the fake reply" }
        let script = dir.appendingPathComponent("claude.sh")
        let body = "#!/bin/sh\nQ=$(cat)\ncase \"$Q\" in *SLOWTURN*) sleep 20;; esac\ncat '\(replyFile.path)'\n"
        try? body.write(to: script, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        SRELead.claudePathOverrideForTests = script.path

        let board = NSPasteboard(name: NSPasteboard.Name("fm.selftest.sre-commands.\(ProcessInfo.processInfo.processIdentifier)"))
        HelmCommandBlock.pasteboardOverrideForTests = board
        defer {
            HelmCommandBlock.pasteboardOverrideForTests = nil
            ConsoleController.sreLeadForegroundOverrideForTests = nil
            board.releaseGlobally()
        }

        let (host, controller, ids) = makeStartedTestConsole(tabCount: 1)
        _ = host
        guard let tab = ids.first else { return "no tab" }
        defer { controller.debugTearDownSRELead(forTabID: tab) }
        controller.debugSelectTab(tab)
        controller.debugStartSRELead(forTabID: tab)
        guard waitUntil({ controller.debugSRELeadPhase(forTabID: tab) == .ready }),
              let chat = controller.debugSRELeadChat(forTabID: tab) else { return "SRE Lead never reached .ready" }
        controller.debugAskSRELead(forTabID: tab, question: "Why is payments-api down?")
        guard waitUntil({ chat.debugCommandBlocks.count == 2 }) else {
            return "the answer rendered \(chat.debugCommandBlocks.count) command blocks, want 2: \(chat.debugMessageTexts())"
        }
        let blocks = chat.debugCommandBlocks
        let contents = blocks.map(\.content)
        guard contents.map(\.command) == [pods, rollback],
              contents.map(\.title) == ["1. See the crash loop", "2. Roll back to revision 41"] else {
            return "blocks show \(contents.map(\.command)) titled \(contents.map(\.title))"
        }
        guard contents[0].tagText == "read-only", contents[0].tagIsDefault,
              contents[1].tagText == "changes the cluster", !contents[1].tagIsDefault else {
            return "tags read \(contents.map(\.tagText))"
        }

        // Copy: exactly the one command.
        blocks[1].copyButton.performClick(nil)
        guard board.string(forType: .string) == rollback else {
            return "Copy put \(board.string(forType: .string)?.debugDescription ?? "nothing") on the pasteboard"
        }
        guard blocks[1].copyButton.title == HelmCommandBlock.copiedTitle else { return "Copy did not say Copied" }
        guard let copyAll = chat.debugCopyAllButtons.last else { return "the answer has no Copy all" }
        copyAll.performClick(nil)
        guard board.string(forType: .string) == "\(pods)\n\(rollback)" else {
            return "Copy all put \(board.string(forType: .string)?.debugDescription ?? "nothing") on the pasteboard"
        }

        // Send with no shell at the prompt: disabled, and a click pastes nothing.
        guard let terminal = controller.debugFocusedTerminalView as? CockpitTerminalView else { return "no terminal" }
        func hover(_ block: HelmCommandBlock) {
            if let event = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                                                  windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) {
                block.mouseEntered(with: event)
            }
        }
        ConsoleController.sreLeadForegroundOverrideForTests = "vim"
        hover(blocks[0])
        guard !blocks[0].sendButton.isHidden, !blocks[0].sendButton.isEnabled,
              blocks[0].sendButton.toolTip?.contains("vim") == true else {
            return "with vim in front, Send: hidden \(blocks[0].sendButton.isHidden), enabled \(blocks[0].sendButton.isEnabled), tip \(blocks[0].sendButton.toolTip ?? "none")"
        }
        blocks[0].sendButton.performClick(nil)
        guard terminal.debugPastedCommandLines.isEmpty else { return "a disabled Send pasted \(terminal.debugPastedCommandLines)" }

        // With a shell in front: one line, no Return, and the note.
        ConsoleController.sreLeadForegroundOverrideForTests = "-zsh"
        hover(blocks[0])
        guard blocks[0].sendButton.isEnabled, blocks[0].sendButton.toolTip == SRELeadSendToTerminal.readyTooltip else {
            return "with zsh in front Send is not enabled (tip \(blocks[0].sendButton.toolTip ?? "none"))"
        }
        let before = terminal.lastUserActivity
        blocks[0].sendButton.performClick(nil)
        guard terminal.debugPastedCommandLines == [Array(pods.utf8)] else {
            return "Send pasted \(terminal.debugPastedCommandLines.map { String(decoding: $0, as: UTF8.self).debugDescription }), want one line of \(pods)"
        }
        guard blocks[0].noteText == SRELeadSendToTerminal.pastedNote else { return "Send's note reads \(blocks[0].noteText ?? "nothing")" }
        guard let after = terminal.lastUserActivity, after != before else {
            return "a Send did not count as the captain's own activity, so the bridge could type onto the pasted line"
        }

        // While a turn runs SRE Lead may type in this tab, so Send waits.
        controller.debugAskSRELead(forTabID: tab, question: "SLOWTURN please")
        guard waitUntil({ chat.debugIsWorking }) else { return "the slow turn never started" }
        guard !blocks[1].sendButton.isEnabled,
              blocks[1].sendButton.toolTip == SRELeadSendToTerminal.Availability.turnRunning.reason else {
            return "during a turn Send is enabled \(blocks[1].sendButton.isEnabled) (tip \(blocks[1].sendButton.toolTip ?? "none"))"
        }
        chat.debugClickSend()
        guard waitUntil({ !chat.debugIsWorking }), blocks[1].sendButton.isEnabled else {
            return "after Stop, Send did not come back (enabled \(blocks[1].sendButton.isEnabled))"
        }
        return nil
    }

    /// Phase 2's two layout traps, measured on resolved frames rather than
    /// a screenshot. A step title must get the whole width it was measured to
    /// wrap at (a second spacer gap once drew it 8pt narrower, and it lost
    /// words), and the answer foot must not truncate "Answered in 18s" when
    /// Copy all joins it in a narrow pane. Widths: the pane's minimum card
    /// (288pt), the default (368pt), and a half-point width for 1x rounding.
    private static func test_commandBlocksKeepTitlesAndTheFootWhole() -> String? {
        let reply = "Roll back.\n\n```sre-steps\n# Roll back to revision 41 and watch the pods\nkubectl rollout undo deployment/payments-api -n payments --to-revision=41\n# See the crash loop\nkubectl get pods -n payments\n```"
        for width in [CGFloat(288), 368, 300.5] {
            let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 1200))
            let chat = SRELeadChatView(frame: host.bounds)
            chat.setCardWidth(width)
            host.addSubview(chat)
            NSLayoutConstraint.activate([
                chat.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                chat.topAnchor.constraint(equalTo: host.topAnchor),
                chat.widthAnchor.constraint(equalToConstant: width),
                chat.heightAnchor.constraint(equalToConstant: 1200),
            ])
            chat.append(SRELeadMessage(role: .assistant, text: reply, elapsed: 18))
            host.layoutSubtreeIfNeeded()
            let blocks = chat.debugCommandBlocks
            guard blocks.count == 2 else { return "at \(width)pt the answer rendered \(blocks.count) blocks" }
            for block in blocks {
                let header = block.debugHeaderFrames
                guard header.title.width + 0.5 >= header.titleWrap else {
                    return "at \(width)pt a step title is \(header.title.width)pt wide but wraps at \(header.titleWrap)pt, so it draws cut off"
                }
                guard header.title.maxX <= header.tag.minX + 0.5, header.tag.maxX <= block.bounds.width + 0.5 else {
                    return "at \(width)pt the title \(header.title) and the tag \(header.tag) overlap or the tag overflows \(block.bounds.width)pt"
                }
            }
            func labels(_ view: NSView) -> [NSTextField] {
                view.subviews.flatMap { sub -> [NSTextField] in
                    if let label = sub as? NSTextField, label.stringValue.hasPrefix("Answered in") { return [label] }
                    return labels(sub)
                }
            }
            guard let time = labels(chat).first else { return "at \(width)pt the answer has no time" }
            guard time.frame.width + 0.5 >= time.fittingSize.width else {
                return "at \(width)pt the foot squeezes \"\(time.stringValue)\" to \(time.frame.width)pt of \(time.fittingSize.width)pt"
            }
        }
        return nil
    }

    private static func test_independentPhasesAndNoChatCrossTalk() -> String? {
        let script = writeFakeClaude()
        defer { try? FileManager.default.removeItem(at: script) }
        SRELead.claudePathOverrideForTests = script.path

        let (window, controller, ids) = makeStartedTestConsole(tabCount: 2)
        _ = window
        guard ids.count == 2 else { return "expected 2 tabs, got \(ids.count)" }
        let (tabA, tabB) = (ids[0], ids[1])

        controller.debugStartSRELead(forTabID: tabA)
        controller.debugStartSRELead(forTabID: tabB)
        guard waitUntil({ controller.debugSRELeadPhase(forTabID: tabA) == .ready && controller.debugSRELeadPhase(forTabID: tabB) == .ready }) else {
            return "expected both tabs to reach .ready independently, got A=\(String(describing: controller.debugSRELeadPhase(forTabID: tabA))) B=\(String(describing: controller.debugSRELeadPhase(forTabID: tabB)))"
        }

        controller.debugAskSRELead(forTabID: tabA, question: "QUESTIONFROMTABA")
        controller.debugAskSRELead(forTabID: tabB, question: "QUESTIONFROMTABB")

        guard waitUntil({
            (controller.debugSRELeadChatTexts(forTabID: tabA) ?? []).contains(where: { $0.contains("QUESTIONFROMTABA") && $0.contains("reply-to") }) &&
            (controller.debugSRELeadChatTexts(forTabID: tabB) ?? []).contains(where: { $0.contains("QUESTIONFROMTABB") && $0.contains("reply-to") })
        }) else {
            return "both tabs' own replies never arrived: A=\(controller.debugSRELeadChatTexts(forTabID: tabA) ?? []) B=\(controller.debugSRELeadChatTexts(forTabID: tabB) ?? [])"
        }

        let textsA = controller.debugSRELeadChatTexts(forTabID: tabA) ?? []
        let textsB = controller.debugSRELeadChatTexts(forTabID: tabB) ?? []
        guard !textsA.contains(where: { $0.contains("QUESTIONFROMTABB") }) else { return "tab A's chat leaked tab B's question/answer: \(textsA)" }
        guard !textsB.contains(where: { $0.contains("QUESTIONFROMTABA") }) else { return "tab B's chat leaked tab A's question/answer: \(textsB)" }
        return nil
    }

    private static func test_tabSwitchRebindsPaneToCurrentTab() -> String? {
        let script = writeFakeClaude()
        defer { try? FileManager.default.removeItem(at: script) }
        SRELead.claudePathOverrideForTests = script.path

        let (window, controller, ids) = makeStartedTestConsole(tabCount: 2)
        _ = window
        let (tabA, tabB) = (ids[0], ids[1])

        controller.debugStartSRELead(forTabID: tabA)
        guard waitUntil({ controller.debugSRELeadPhase(forTabID: tabA) == .ready }) else {
            return "tab A never reached .ready"
        }
        // Tab A is current (the last-opened/selected tab is B, so select A
        // explicitly first to establish the known "started tab is current" state).
        controller.debugSelectTab(tabA)
        guard controller.debugSRELeadShowingEmptyState() == false else { return "tab A (started) incorrectly showed the empty state" }
        guard controller.debugSRELeadPaneOpen() else { return "tab A has an active session - the pane must be open, not closed" }
        guard (controller.debugSRELeadChatTexts(forTabID: tabA) ?? []).contains(where: { $0.contains("SRE Lead is ready") }) else {
            return "tab A's own transcript should already contain the ready status message"
        }

        // Bug 1 (`fm/grandline-sre-lead-polish`): switching to a tab with no
        // `sreLead` state at all must show the pane fully CLOSED - not just
        // the empty state rendered inside a still-open pane. Asserting on
        // the width constraint directly (not just the empty-state flag) is
        // what actually catches the regression this fix targets.
        controller.debugSelectTab(tabB)
        guard controller.debugSRELeadShowingEmptyState() == true else { return "tab B (never started) should show the empty state, not tab A's chat or a blank pane" }
        guard controller.debugSRELeadPhase(forTabID: tabB) == nil else { return "tab B should have no SRE Lead state at all" }
        guard !controller.debugSRELeadPaneOpen() else { return "tab B has no SRE Lead state - the pane must be fully closed, not open showing the empty state" }

        controller.debugSelectTab(tabA)
        guard controller.debugSRELeadShowingEmptyState() == false else { return "switching back to tab A should show its chat again, not the empty state" }
        guard controller.debugSRELeadPaneOpen() else { return "switching back to tab A should reopen the pane" }
        guard (controller.debugSRELeadChatTexts(forTabID: tabA) ?? []).contains(where: { $0.contains("SRE Lead is ready") }) else {
            return "tab A's prior transcript should still be intact after switching away and back"
        }
        return nil
    }

    private static func test_fifthTabStartsSixthIsRefused() -> String? {
        let script = writeFakeClaude()
        defer { try? FileManager.default.removeItem(at: script) }
        SRELead.claudePathOverrideForTests = script.path

        let (window, controller, ids) = makeStartedTestConsole(tabCount: 6)
        _ = window
        guard ids.count == 6 else { return "expected 6 tabs, got \(ids.count)" }

        for id in ids.prefix(5) {
            controller.debugStartSRELead(forTabID: id)
        }
        guard controller.debugActiveSRELeadCount() == 5 else {
            return "expected exactly 5 active SRE Lead tabs after starting the first 5, got \(controller.debugActiveSRELeadCount())"
        }

        // Attempting a 6th must not crash (this test completing at all is
        // part of that proof) and must not silently start either.
        //
        // UI-61 moved the refusal to `HelmConfirm.notice`, which runs a real
        // modal session: unanswered, it waits forever on a CI runner (it hit
        // the 300s bound). The suite answers it through the component's own
        // seam, and the answer proves the refusal was *said*, not just done.
        var notices: [String] = []
        HelmConfirm.responderForTests = { request in
            notices.append(request.title)
            return .confirm
        }
        defer { HelmConfirm.responderForTests = nil }
        let sixth = ids[5]
        controller.debugStartSRELead(forTabID: sixth)
        guard notices == ["SRE Lead limit reached"] else {
            return "the refused 6th tab should tell the captain why, once - notices were \(notices)"
        }
        guard controller.debugActiveSRELeadCount() == 5 else {
            return "a 6th tab should be refused, not silently started - active count is now \(controller.debugActiveSRELeadCount())"
        }
        guard controller.debugSRELeadPhase(forTabID: sixth) == nil else {
            return "the refused 6th tab should have no SRE Lead state at all, got \(String(describing: controller.debugSRELeadPhase(forTabID: sixth)))"
        }
        return nil
    }

    private static func test_closingATabOnlyTearsDownItsOwnSession() -> String? {
        let script = writeFakeClaude()
        defer { try? FileManager.default.removeItem(at: script) }
        SRELead.claudePathOverrideForTests = script.path

        let (window, controller, ids) = makeStartedTestConsole(tabCount: 2)
        _ = window
        let (tabA, tabB) = (ids[0], ids[1])

        controller.debugStartSRELead(forTabID: tabA)
        controller.debugStartSRELead(forTabID: tabB)
        guard waitUntil({ controller.debugSRELeadPhase(forTabID: tabA) == .ready && controller.debugSRELeadPhase(forTabID: tabB) == .ready }) else {
            return "both tabs should reach .ready before this test closes one of them"
        }
        guard controller.debugSRELeadPaneOpen() else { return "pane should be open with two active sessions" }

        controller.debugCloseTab(id: tabA)

        guard controller.debugSRELeadPhase(forTabID: tabA) == nil else {
            return "tab A no longer exists after being closed, so it should report no SRE Lead state"
        }
        guard controller.debugSRELeadPhase(forTabID: tabB) == .ready else {
            return "closing tab A must not disturb tab B's own still-running session, got \(String(describing: controller.debugSRELeadPhase(forTabID: tabB)))"
        }
        guard (controller.debugSRELeadChatTexts(forTabID: tabB) ?? []).contains(where: { $0.contains("SRE Lead is ready") }) else {
            return "tab B's own chat/transcript should be completely unaffected by tab A's close"
        }
        guard controller.debugSRELeadPaneOpen() else {
            return "the pane should stay open - tab B still has an active session"
        }
        return nil
    }

    /// **A captain's scrollback survives SRE Lead opening and closing.**
    ///
    /// Any frame change on a SwiftTerm `TerminalView` triggers
    /// `resize(cols:rows:)`, and upstream that reflows the buffer at the new
    /// column count, which can truncate scrollback a captain built up logging
    /// into a bastion (`fm/cockpit-sre-lead-ux-fixes`). For a while the pane
    /// overlaid the terminal to avoid the resize, which hid its last 44 to 45
    /// columns. Vendored patch 9 ("a resize never changes the text") fixed the
    /// reflow itself, so the pane now sits beside the terminal and the
    /// terminal really narrows (`fm/grandline-sre-lead-redesign`).
    ///
    /// This proves both halves end to end, through the real toggle path: fill
    /// a real tab's buffer with known content, open SRE Lead (the terminal
    /// loses columns, never rows), close it (the columns come back), and diff
    /// the whole buffer - scrollback included, since `getBufferAsData` walks
    /// every line the circular buffer holds. The comparison ignores
    /// whitespace, because a narrower grid pads and wraps the same characters
    /// differently, but every character and every seeded line must survive.
    private static func test_scrollbackSurvivesSRELeadToggle() -> String? {
        let script = writeFakeClaude()
        defer { try? FileManager.default.removeItem(at: script) }
        SRELead.claudePathOverrideForTests = script.path

        // The tab's ssh process fails fast against 127.0.0.1 and exits, which
        // by default schedules an auto-reconnect 2s later - a second process
        // writing into the very buffer this test diffs. Turned off for the
        // duration and restored afterwards. (Restoring writes an explicit
        // value where the key may have been absent; the getter defaults absent
        // to `true`, so the effective setting is unchanged either way.)
        let previousAutoReconnect = AppSettings.shared.autoReconnect
        AppSettings.shared.autoReconnect = false
        defer { AppSettings.shared.autoReconnect = previousAutoReconnect }

        let (window, controller, ids) = makeStartedTestConsole(tabCount: 1)
        _ = window
        guard let tab = ids.first else { return "expected 1 tab, got \(ids.count)" }
        controller.debugSelectTab(tab)

        guard let terminal = controller.debugCurrentTerminal() else { return "no Terminal behind the current tab" }

        // Settle before establishing the baseline - and settle on *positive
        // evidence of completion*, not on the absence of change.
        //
        // This wait was two sequential "two consecutive equal reads" loops
        // (one for output length, one for geometry) and it failed ~36% of
        // windowed CI runs in two different ways, both of which are the same
        // mistake: `waitUntil` polls every 50ms, so "two consecutive equal
        // reads" is 50ms of stability, and 50ms of stability cannot tell
        // *settled* apart from *has not begun*.
        //
        //  - Geometry (run 34012509772, "80x25 -> 115x36"): 80x25 is
        //    SwiftTerm's untouched default. Two reads before AppKit's first
        //    real layout are trivially equal, so the loop declared victory at
        //    the default and the first real layout landed later, during the
        //    `.ready` wait - reading as a resize the toggle never performed.
        //  - Content (three runs, an identical 19093 -> 19191): the +98 is
        //    `processTerminated`'s own `[process ended (exit N) - ...]` notice
        //    (`ConsoleController+Tabs.swift`), one buffer line wide. The ssh
        //    child to 127.0.0.1 had not exited yet; a 50ms gap between two
        //    writes satisfied the loop, and the notice landed after the
        //    baseline snapshot. Not "a shell that might emit anything at any
        //    time" - one deterministic, identifiable write.
        //
        // So: wait for that notice to actually be in the buffer, which is the
        // last write anything makes to this terminal (the child is gone,
        // auto-reconnect is off above, and SRE Lead writes to its own chat
        // view, never here) - and require BOTH length and geometry to hold
        // still across `requiredStableReads` consecutive polls of one combined
        // loop, so settling one cannot perturb the other. Waiting for the
        // child to exit also buys ~a second of pumped runloop, by which point
        // AppKit's first layout has certainly landed.
        let requiredStableReads = 10          // x 50ms poll = ~0.5s of real stillness
        var stableReads = 0
        var lastSignature = ""
        let settled = waitUntil(timeout: 30) {
            controller.view.layoutSubtreeIfNeeded()
            let output = controller.debugCurrentTerminalOutput() ?? ""
            let signature = "\(terminal.cols)x\(terminal.rows)|\(output.count)"
            stableReads = (signature == lastSignature) ? stableReads + 1 : 0
            lastSignature = signature
            return output.contains(processEndedMarker) && stableReads >= requiredStableReads
        }
        guard settled else {
            let output = controller.debugCurrentTerminalOutput() ?? ""
            return "the tab never went quiet: processEnded=\(output.contains(processEndedMarker)) "
                + "size=\(terminal.cols)x\(terminal.rows) len=\(output.count) "
                + "stableReads=\(stableReads)/\(requiredStableReads). Without a settled tab this case "
                + "measures the ssh child's own output and AppKit's first layout, not the SRE Lead toggle."
        }

        // A baseline taken at SwiftTerm's untouched default means no real
        // layout ever happened, which makes the cols/rows assertions below
        // meaningless rather than merely fragile - the same class of guard as
        // the seeded-content check further down.
        guard (terminal.cols, terminal.rows) != (80, 25) else {
            return "the terminal is still at SwiftTerm's untouched 80x25 default, so AppKit never laid "
                + "it out and the column assertions below would be vacuous"
        }

        // Comfortably more than one screen, so real lines are pushed into
        // scrollback rather than all still being on the visible buffer -
        // scrollback is what a reflow truncates.
        for i in 1...300 {
            terminal.feed(text: "SCROLLBACK-LINE-\(i) the quick brown fox jumps over the lazy dog\r\n")
        }
        controller.view.layoutSubtreeIfNeeded()

        guard let before = controller.debugCurrentTerminalOutput() else { return "no buffer snapshot before the toggle" }
        let (colsBefore, rowsBefore) = (terminal.cols, terminal.rows)
        guard before.contains("SCROLLBACK-LINE-1 "), before.contains("SCROLLBACK-LINE-300 ") else {
            return "the baseline buffer is missing the seeded content, so this test would pass vacuously"
        }
        guard !controller.debugSRELeadPaneOpen() else { return "the pane should start closed" }

        // Open: the real path a captain takes, which is also what turns the
        // card look on (`setSRELeadPaneOpen` -> `updateTerminalCardStyle`).
        controller.debugStartSRELead(forTabID: tab)
        guard waitUntil({ controller.debugSRELeadPhase(forTabID: tab) == .ready }) else {
            return "the tab never reached .ready, so the pane/card never actually toggled"
        }
        guard controller.debugSRELeadPaneOpen() else { return "the pane must be open after starting SRE Lead" }
        controller.view.layoutSubtreeIfNeeded()

        func text(_ buffer: String) -> String { buffer.filter { !$0.isWhitespace } }
        func missingLines(_ buffer: String) -> [Int] {
            (1...300).filter { !buffer.contains("SCROLLBACK-LINE-\($0) ") }
        }

        guard let afterOpen = controller.debugCurrentTerminalOutput() else { return "no buffer snapshot after opening" }
        // The pane takes its width from the terminal now, so the terminal
        // must have lost columns - the opposite of what this case once held.
        guard terminal.cols < colsBefore, terminal.rows == rowsBefore else {
            return "opening SRE Lead should narrow the terminal and keep its rows: "
                + "\(colsBefore)x\(rowsBefore) -> \(terminal.cols)x\(terminal.rows)"
        }
        guard text(afterOpen) == text(before) else {
            return "opening SRE Lead changed the buffer's text (\(text(before).count) -> \(text(afterOpen).count) "
                + "non-space chars), missing lines \(missingLines(afterOpen).prefix(5))"
        }

        // Close again, the same real path.
        controller.debugTearDownSRELead(forTabID: tab)
        guard !controller.debugSRELeadPaneOpen() else { return "the pane must be closed after tearing SRE Lead down" }
        controller.view.layoutSubtreeIfNeeded()

        guard let afterClose = controller.debugCurrentTerminalOutput() else { return "no buffer snapshot after closing" }
        guard terminal.cols == colsBefore, terminal.rows == rowsBefore else {
            return "closing SRE Lead should give the terminal its columns back: "
                + "\(colsBefore)x\(rowsBefore) -> \(terminal.cols)x\(terminal.rows)"
        }
        guard text(afterClose) == text(before), missingLines(afterClose).isEmpty else {
            return "closing SRE Lead changed the buffer's text (\(text(before).count) -> \(text(afterClose).count) "
                + "non-space chars), missing lines \(missingLines(afterClose).prefix(5))"
        }
        return nil
    }
}

// MARK: - The pane beside the terminal

// `fm/grandline-sre-lead-redesign`, phase 1: the SRE Lead pane sits beside
// the terminal, the captain can drag it or fold it to a rail, and a click
// anywhere in its prompt well reaches the composer. These cases run inside
// this suite (CI's headless lane), on the same real host page
// with no window, and measure where things really landed after a layout pass.
//
// The scout reproduced three bugs, and each has a case here:
//   * the pane overlaid the terminal and hid its last 44 to 45 columns
//     (`paneSitsBesideTheTerminal`),
//   * a click on the well's padding, its prompt glyph or its placeholder did
//     not reach the text view (`everyClickInTheWellReachesTheComposer`),
//   * focus after an answer went to a view that cannot hold it. That one
//     needs a real window, so it is in `SRELeadFocusWindowChecks`
//     (`ConsoleFixesWindowChecks.swift`).

extension SRELeadPerTabSelfTest {

    static let paneLayoutCases: [(String, () -> String?)] = [
        ("paneSitsBesideTheTerminal", test_paneSitsBesideTheTerminal),
        ("paneKeepsTheTerminalUsableAsTheWindowNarrows", test_paneKeepsTheTerminalUsableAsTheWindowNarrows),
        ("dividerDragResizesSavesAndRewraps", test_dividerDragResizesSavesAndRewraps),
        ("railCollapsesAndExpands", test_railCollapsesAndExpands),
        ("everyClickInTheWellReachesTheComposer", test_everyClickInTheWellReachesTheComposer),
        ("commandJIsInTheGoMenu", test_commandJIsInTheGoMenu),
    ]

    // MARK: Helpers

    /// A host page with one tab whose SRE Lead is ready, `width` points wide.
    /// The saved pane width is cleared first, so every case starts at 380.
    static func makeReadyPane(width: CGFloat) -> (host: NSView, controller: ConsoleController, tab: UUID, script: URL)? {
        AppDefaults.store.removeObject(forKey: ConsoleController.sreLeadPaneWidthKey)
        let script = writeFakeClaude()
        SRELead.claudePathOverrideForTests = script.path
        let (host, controller, ids) = makeStartedTestConsole(tabCount: 1)
        guard let tab = ids.first else { return nil }
        resize(host, controller, width: width)
        controller.debugStartSRELead(forTabID: tab)
        guard waitUntil({ controller.debugSRELeadPhase(forTabID: tab) == .ready }) else { return nil }
        resize(host, controller, width: width)
        return (host, controller, tab, script)
    }

    /// Resizes the page the way a window resize does, then lays it out. The
    /// pane re-fits in `viewDidLayout`, which changes a constraint, so it
    /// takes a second pass to land.
    static func resize(_ host: NSView, _ controller: ConsoleController, width: CGFloat) {
        host.setFrameSize(NSSize(width: width, height: 600))
        controller.view.frame = host.bounds
        controller.view.layoutSubtreeIfNeeded()
        controller.view.layoutSubtreeIfNeeded()
    }

    static func cleanUpPane(_ script: URL) {
        try? FileManager.default.removeItem(at: script)
        AppDefaults.store.removeObject(forKey: ConsoleController.sreLeadPaneWidthKey)
    }

    /// A mouse event at `x`, for the divider's own handlers. With no window
    /// `locationInWindow` is the location given, which is all the divider
    /// reads.
    static func mouse(_ type: NSEvent.EventType, x: CGFloat, clicks: Int = 1) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 300), modifierFlags: [],
                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                           eventNumber: 0, clickCount: clicks, pressure: 1)
    }

    /// A real drag on the divider, through its own `mouseDown`,
    /// `mouseDragged` and `mouseUp`.
    static func drag(_ divider: SRELeadPaneDivider, from start: CGFloat, to end: CGFloat) {
        guard let down = mouse(.leftMouseDown, x: start), let mid = mouse(.leftMouseDragged, x: (start + end) / 2),
              let moved = mouse(.leftMouseDragged, x: end), let up = mouse(.leftMouseUp, x: end) else { return }
        divider.mouseDown(with: down)
        divider.mouseDragged(with: mid)
        divider.mouseDragged(with: moved)
        divider.mouseUp(with: up)
    }

    /// The layout contract at one page width, or what broke it.
    static func besideTheTerminalFailure(_ controller: ConsoleController, width: CGFloat, paneWidth: CGFloat) -> String? {
        let pad = HelmMetrics.s3
        let pane = controller.debugSRELeadPaneFrame
        let content = controller.debugContentFrame
        let card = controller.debugTerminalCardRect
        let sreCard = controller.debugSRELeadCardFrame
        guard let terminal = controller.debugCurrentTerminalFrameInRoot else { return "no terminal at width \(width)" }
        if abs(pane.width - paneWidth) > 1 { return "at \(width)pt the pane is \(pane.width)pt wide, want \(paneWidth)" }
        if abs(pane.maxX - width) > 1 { return "at \(width)pt the pane ends at \(pane.maxX), not the page's edge" }
        // The scout's bug: the terminal ran on under the pane.
        if terminal.maxX > pane.minX + 0.5 {
            return "at \(width)pt the terminal runs under the pane: terminal ends at \(terminal.maxX), pane starts at \(pane.minX)"
        }
        if abs(content.maxX - pane.minX) > 0.5 {
            return "at \(width)pt the terminal area ends at \(content.maxX), not where the pane starts (\(pane.minX))"
        }
        if abs((sreCard.minX - card.maxX) - pad) > 1 {
            return "at \(width)pt the gap between the two cards is \(sreCard.minX - card.maxX)pt, want \(pad)"
        }
        if abs(sreCard.maxX - (pane.maxX - pad)) > 1 {
            return "at \(width)pt the SRE Lead card ends at \(sreCard.maxX), want \(pane.maxX - pad)"
        }
        return nil
    }

    // MARK: Cases

    /// The pane used to overlay the terminal's trailing edge. It now ends
    /// the terminal's area, at every width the window can take, including a
    /// half-point one that a 1x runner rounds differently.
    static func test_paneSitsBesideTheTerminal() -> String? {
        guard let (host, controller, tab, script) = makeReadyPane(width: 1270) else {
            return "the tab never reached .ready"
        }
        defer { cleanUpPane(script) }
        guard controller.debugSRELeadPaneOpen(), controller.debugCardChromeDrawsPaneShadow else {
            return "the pane is not open after starting SRE Lead"
        }
        for width: CGFloat in [900, 1100, 1270, 1512, 1512.5] {
            resize(host, controller, width: width)
            if let failure = besideTheTerminalFailure(controller, width: width, paneWidth: 380) { return failure }
        }
        // Closed, the terminal area is the whole page again.
        controller.debugTearDownSRELead(forTabID: tab)
        resize(host, controller, width: 1270)
        guard !controller.debugSRELeadPaneOpen() else { return "the pane stayed open after tearing SRE Lead down" }
        let content = controller.debugContentFrame
        guard abs(content.maxX - 1270) < 0.5 else {
            return "with SRE Lead closed the terminal area ends at \(content.maxX), not the page's edge"
        }
        guard !controller.debugCardChromeDrawsPaneShadow else {
            return "the terminal card still draws the SRE Lead card's shadow with the pane closed"
        }
        return nil
    }

    /// A wide saved pane gives way as the window narrows, so the terminal
    /// keeps `sreLeadMinTerminalWidth`, and grows back when it widens.
    static func test_paneKeepsTheTerminalUsableAsTheWindowNarrows() -> String? {
        guard let (host, controller, _, script) = makeReadyPane(width: 1512) else {
            return "the tab never reached .ready"
        }
        defer { cleanUpPane(script) }
        let divider = controller.debugSRELeadDivider
        drag(divider, from: 900, to: 600)
        resize(host, controller, width: 1512)
        guard abs(controller.debugSRELeadPaneFrame.width - 640) < 1 else {
            return "a drag past the maximum left the pane at \(controller.debugSRELeadPaneFrame.width)pt, want 640"
        }
        resize(host, controller, width: 900)
        let narrow = controller.debugSRELeadPaneFrame.width
        guard abs(narrow - 480) < 1 else {
            return "at 900pt a 640pt pane should give way to 480pt (900 - 420 for the terminal), got \(narrow)"
        }
        if let failure = besideTheTerminalFailure(controller, width: 900, paneWidth: 480) { return failure }
        resize(host, controller, width: 1512)
        guard abs(controller.debugSRELeadPaneFrame.width - 640) < 1 else {
            return "widening the window again left the pane at \(controller.debugSRELeadPaneFrame.width)pt, want its saved 640"
        }
        return nil
    }

    /// Dragging the divider sets the width, saves it, and re-wraps the
    /// thread at the new width. A double-click puts back the default.
    static func test_dividerDragResizesSavesAndRewraps() -> String? {
        guard let (host, controller, tab, script) = makeReadyPane(width: 1270) else {
            return "the tab never reached .ready"
        }
        defer { cleanUpPane(script) }
        guard let chat = controller.debugSRELeadChat(forTabID: tab) else { return "no chat for the tab" }
        controller.debugAskSRELead(forTabID: tab, question: "why are the pods pending")
        guard waitUntil({ (controller.debugSRELeadChatTexts(forTabID: tab) ?? []).contains { $0.contains("reply-to:") } }) else {
            return "the fake claude never answered"
        }
        controller.view.layoutSubtreeIfNeeded()
        guard let before = chat.debugWrappingWidths.max() else {
            return "the thread has no wrapping label, so the re-wrap check would be vacuous"
        }
        let divider = controller.debugSRELeadDivider
        guard !divider.isHidden else { return "the divider is hidden with the pane open" }

        drag(divider, from: 700, to: 600)
        resize(host, controller, width: 1270)
        let dragged = controller.debugSRELeadPaneFrame.width
        guard abs(dragged - 480) < 1 else { return "a 100pt drag to the left left the pane at \(dragged)pt, want 480" }
        let saved = AppDefaults.store.double(forKey: ConsoleController.sreLeadPaneWidthKey)
        guard abs(saved - 480) < 1 else { return "the dragged width was not saved (\(saved))" }
        guard let after = chat.debugWrappingWidths.max(), abs((after - before) - 100) < 1 else {
            return "the thread did not re-wrap 100pt wider: \(before) -> \(chat.debugWrappingWidths.max() ?? -1)"
        }
        if let failure = besideTheTerminalFailure(controller, width: 1270, paneWidth: 480) { return failure }

        drag(divider, from: 700, to: 1600)
        resize(host, controller, width: 1270)
        guard abs(controller.debugSRELeadPaneFrame.width - 300) < 1 else {
            return "a drag past the minimum left the pane at \(controller.debugSRELeadPaneFrame.width)pt, want 300"
        }

        guard let down = mouse(.leftMouseDown, x: 700, clicks: 2), let up = mouse(.leftMouseUp, x: 700, clicks: 2) else {
            return "could not build a double-click"
        }
        divider.mouseDown(with: down)
        divider.mouseUp(with: up)
        resize(host, controller, width: 1270)
        guard abs(controller.debugSRELeadPaneFrame.width - 380) < 1 else {
            return "a double-click left the pane at \(controller.debugSRELeadPaneFrame.width)pt, want the default 380"
        }
        guard AppDefaults.store.object(forKey: ConsoleController.sreLeadPaneWidthKey) == nil else {
            return "a double-click kept the saved width"
        }

        // The saved width is what the next open uses.
        drag(divider, from: 700, to: 600)
        controller.debugTearDownSRELead(forTabID: tab)
        controller.debugStartSRELead(forTabID: tab)
        guard waitUntil({ controller.debugSRELeadPhase(forTabID: tab) == .ready }) else { return "the restart never reached .ready" }
        resize(host, controller, width: 1270)
        guard abs(controller.debugSRELeadPaneFrame.width - 480) < 1 else {
            return "SRE Lead reopened at \(controller.debugSRELeadPaneFrame.width)pt, not the saved 480"
        }

        // FA-O-04: VoiceOver can resize the pane too. The bar's value is the
        // pane's width, and an increment or a decrement moves it a step
        // through the drag's own path, so it is clamped and saved the same.
        let bar = controller.debugSRELeadDivider
        guard (bar.accessibilityValue() as? Int) == 480 else {
            return "VoiceOver reads the bar's value as \(String(describing: bar.accessibilityValue())), not the pane's 480"
        }
        let step = SRELeadPaneDivider.accessibilityStep
        guard bar.accessibilityPerformIncrement() else { return "VoiceOver's increment was refused" }
        resize(host, controller, width: 1270)
        guard abs(controller.debugSRELeadPaneFrame.width - (480 + step)) < 1,
              abs(AppDefaults.store.double(forKey: ConsoleController.sreLeadPaneWidthKey) - (480 + step)) < 1 else {
            return "VoiceOver's increment left the pane at \(controller.debugSRELeadPaneFrame.width)pt, want \(480 + step) saved"
        }
        for _ in 0..<20 { _ = bar.accessibilityPerformDecrement() }
        resize(host, controller, width: 1270)
        guard abs(controller.debugSRELeadPaneFrame.width - 300) < 1 else {
            return "VoiceOver's decrements went past the minimum: \(controller.debugSRELeadPaneFrame.width)pt, want 300"
        }
        return nil
    }

    /// The hero's collapse button folds the pane to its rail, giving the
    /// terminal back its width, and the rail opens it out again.
    static func test_railCollapsesAndExpands() -> String? {
        guard let (host, controller, tab, script) = makeReadyPane(width: 1270) else {
            return "the tab never reached .ready"
        }
        defer { cleanUpPane(script) }
        guard let open = controller.debugCurrentTerminalFrameInRoot else { return "no terminal" }

        controller.debugSRELeadCollapseButton.performClick(nil)
        resize(host, controller, width: 1270)
        let railWidth = SRELeadPaneRail.width + HelmMetrics.s3
        guard controller.debugSRELeadPaneCollapsed else { return "the collapse button did not fold the pane" }
        guard abs(controller.debugSRELeadPaneFrame.width - railWidth) < 1 else {
            return "the folded pane is \(controller.debugSRELeadPaneFrame.width)pt wide, want the rail's \(railWidth)"
        }
        guard !controller.debugSRELeadRail.isHidden, controller.debugSRELeadCardHidden,
              controller.debugSRELeadDivider.isHidden else {
            return "folded, the rail should show and the card and divider should not"
        }
        guard let folded = controller.debugCurrentTerminalFrameInRoot, folded.width > open.width + 300 else {
            return "folding did not give the terminal its width back"
        }
        guard folded.maxX <= controller.debugSRELeadPaneFrame.minX + 0.5 else { return "the terminal runs under the rail" }
        guard controller.debugSRELeadPhase(forTabID: tab) == .ready else { return "folding stopped the session" }

        guard controller.debugSRELeadRail.debugPressView.accessibilityPerformPress() else {
            return "the rail does not answer a press"
        }
        resize(host, controller, width: 1270)
        guard !controller.debugSRELeadPaneCollapsed, abs(controller.debugSRELeadPaneFrame.width - 380) < 1,
              !controller.debugSRELeadCardHidden, controller.debugSRELeadRail.isHidden else {
            return "the rail did not open the pane back out (\(controller.debugSRELeadPaneFrame.width)pt)"
        }
        return besideTheTerminalFailure(controller, width: 1270, paneWidth: 380)
    }

    /// The scout's click bug, as geometry: every point of the well reaches
    /// the composer's text view, except the send button while it can send,
    /// which keeps its own clicks. Before the fix only 38% of the well did.
    static func test_everyClickInTheWellReachesTheComposer() -> String? {
        guard let (_, controller, tab, script) = makeReadyPane(width: 1270) else {
            return "the tab never reached .ready"
        }
        defer { cleanUpPane(script) }
        guard let chat = controller.debugSRELeadChat(forTabID: tab) else { return "no chat for the tab" }
        controller.view.layoutSubtreeIfNeeded()
        let well = chat.debugWell
        let textView = chat.debugComposerTextView
        guard let parent = well.superview, well.bounds.width > 100, well.bounds.height > 20 else {
            return "the well is not laid out (\(well.frame))"
        }

        /// Every 4pt of the well: how many points reach the text view, how
        /// many an enabled control, and the first few that reach neither.
        func sweep() -> (outsideText: Int, toText: Int, toControl: Int, strays: [String]) {
            let textFrame = textView.convert(textView.bounds, to: well)
            var outsideText = 0, toText = 0, toControl = 0
            var strays: [String] = []
            var y = well.bounds.minY + 1
            while y < well.bounds.maxY {
                var x = well.bounds.minX + 1
                while x < well.bounds.maxX {
                    let point = NSPoint(x: x, y: y)
                    if !textFrame.contains(point) { outsideText += 1 }
                    let hit = well.hitTest(well.convert(point, to: parent))
                    if hit === textView {
                        toText += 1
                    } else if let hit, hit.ancestorOrSelf(ofType: NSControl.self).map({ $0.action != nil && $0.isEnabled }) == true {
                        toControl += 1
                    } else if strays.count < 3 {
                        strays.append("(\(Int(x)), \(Int(y))) -> \(hit.map { String(describing: type(of: $0)) } ?? "nil")")
                    }
                    x += 4
                }
                y += 4
            }
            return (outsideText, toText, toControl, strays)
        }

        // Empty: the send button cannot send, so a click on it focuses the
        // field like any other point of the well.
        let empty = sweep()
        // Discriminating power: the grid really covers the well's padding.
        guard empty.outsideText > 20 else {
            return "only \(empty.outsideText) points fell outside the text view, so this proves nothing"
        }
        guard empty.strays.isEmpty, empty.toControl == 0 else {
            return "with an empty composer, points miss it: \(empty.strays.joined(separator: ", ")) "
                + "(\(empty.toText) reach it, \(empty.toControl) reach a control)"
        }
        // The placeholder is the one most likely to be clicked.
        let placeholder = well.debugPlaceholderLabel
        let center = placeholder.convert(NSPoint(x: placeholder.bounds.midX, y: placeholder.bounds.midY), to: parent)
        guard well.hitTest(center) === textView else { return "a click on the placeholder misses the composer" }

        // With a question typed, the send button takes its own clicks.
        textView.insertText("why are the pods pending", replacementRange: textView.selectedRange())
        controller.view.layoutSubtreeIfNeeded()
        let typed = sweep()
        guard typed.toControl > 0 else { return "with a question typed, no point reaches the send button" }
        guard typed.strays.isEmpty else {
            return "with a question typed, points miss the composer: \(typed.strays.joined(separator: ", "))"
        }
        return nil
    }

    /// ⌘J is a real item in the Go menu, aimed at the console's own action
    /// through the responder chain. `NavigationCoherenceSelfTest` already
    /// fails the run on a duplicate chord.
    static func test_commandJIsInTheGoMenu() -> String? {
        let menu = AppDelegate().buildMenu(installing: false)
        let items = menu.items.flatMap { $0.submenu?.items ?? [] }
        guard let item = items.first(where: { $0.keyEquivalent == "j" && $0.keyEquivalentModifierMask == [.command] }) else {
            return "no ⌘J item in the menu bar"
        }
        guard item.action == #selector(ConsoleController.toggleSRELeadFocus(_:)), item.target == nil else {
            return "⌘J does not reach the console through the responder chain (\(String(describing: item.action)))"
        }
        return nil
    }
}

private extension NSView {
    func ancestorOrSelf<T: NSView>(ofType type: T.Type) -> T? {
        var current: NSView? = self
        while let view = current {
            if let match = view as? T { return match }
            current = view.superview
        }
        return nil
    }
}

// MARK: - SRELeadPerTabSelfTest+Evidence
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

extension SRELeadPerTabSelfTest {

    // Every suite runs on the main thread; the evidence trail is main-actor.
    static let evidenceCases: [(String, () -> String?)] = [
        ("evidenceRunsThroughTheBridgeAndIsChecked",
         { MainActor.assumeIsolated { test_evidenceRunsThroughTheBridgeAndIsChecked() } }),
        ("evidenceRowsKeepTheQuoteWholeAtEveryWidth",
         { MainActor.assumeIsolated { test_evidenceRowsKeepTheQuoteWholeAtEveryWidth() } }),
        ("anAnswerBecomesTheIncidentCard",
         { MainActor.assumeIsolated { test_anAnswerBecomesTheIncidentCard() } }),
        ("theIncidentCardFitsAtEveryWidth",
         { MainActor.assumeIsolated { test_theIncidentCardFitsAtEveryWidth() } }),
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

    @MainActor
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
    @MainActor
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

    // MARK: Phase 4: the incident card

    static let incidentPodLine = "payments-api-7f9c6d8b5d-x2k4p 0/1 CrashLoopBackOff 14"
    static let incidentFollowUps = ["Why did 2.14.0 move to pg-driver 9?", "Is the database requiring TLS?"]

    /// Design A's whole answer: a verdict, a Finding, five claims (one past
    /// the fold), six steps (two past it) and two follow-up questions.
    static func incidentReply(claims: Int = 5, steps: Int = 6, firstCall: Int = 1) -> String {
        let claimLines = (1..<claims).map { "# Pods restart, seen by check \($0)\n[\(firstCall)] \(incidentPodLine)" }
            + ["# The driver refuses the setting\n[\(firstCall + 1)] \(evidenceQuote)"]
        let stepLines = (1...steps).map { "# Step \($0)\nkubectl get pods -n payments -l app=payments-api,step=\($0)" }
        return """
        ```sre-verdict
        state: Crash loop
        severity: critical
        subject: payments-api · payments
        since: 21:14
        confidence: high
        ```

        **Finding:** `payments-api` crash-loops on `sslmode=prefer` since the 2.14.0 rollout.

        **Recommended next action:** Roll back to revision 41.

        ```sre-evidence
        \(claimLines.joined(separator: "\n"))
        ```

        ```sre-steps
        \(stepLines.joined(separator: "\n"))
        ```

        ```sre-followups
        \(incidentFollowUps.joined(separator: "\n"))
        ```
        """
    }

    /// The commands run while the turn is in flight, as they do live: the
    /// fake `claude` waits before it answers.
    @MainActor
    private static func test_anAnswerBecomesTheIncidentCard() -> String? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("sre-phase4-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        guard writeReply(incidentReply(firstCall: 2), in: dir) != nil else { return "could not write the fake reply" }
        let script = dir.appendingPathComponent("claude.sh")
        let slow = "#!/bin/sh\ncat > /dev/null\nsleep 2\ncat '\(dir.appendingPathComponent("reply.json").path)'\n"
        guard (try? slow.write(to: script, atomically: true, encoding: .utf8)) != nil else { return "could not slow the fake" }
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
              let view = controller.debugTerminal(forTabID: tab), let trail = Optional(view.ensureEvidenceTrail()) else {
            return "SRE Lead never reached .ready with a bridge and a terminal"
        }
        _ = waitUntil(timeout: 5) { controller.debugCurrentTerminalOutput()?.contains("[process ended") == true }
        view.feed(text: (1...60).map { "earlier output \($0)" }.joined(separator: "\r\n") + "\r\n")

        // A command before the question belongs to no answer's timeline.
        guard case .success = runThroughBridge(command: "kubectl get ns", output: ["default"], bridge: bridge,
                                               bridgeDir: bridgeDir, view: view) else { return "the warm-up command failed" }
        controller.debugAskSRELead(forTabID: tab, question: "Why is payments-api crash looping?")
        let commands = ["kubectl get pods -n payments -l app=payments-api",
                        "kubectl logs deploy/payments-api -n payments --previous"]
        let outputs = [["NAME READY STATUS RESTARTS", incidentPodLine],
                       ["starting payments-api 2.14.0", "", evidenceQuote, "", "exiting with status 1"]]
        for (command, output) in zip(commands, outputs) {
            let ran = runThroughBridge(command: command, output: output, bridge: bridge, bridgeDir: bridgeDir, view: view)
            if case .failure(let why) = ran { return why.message }
        }
        guard waitUntil({ chat.debugTimelineRows.count == 2 }) else {
            return "the answer's timeline has \(chat.debugTimelineRows.map(\.entry.number)): \(chat.debugMessageTexts())"
        }

        // The verdict heads the card, and the blocks it came from are gone.
        let wantVerdict = "Critical, Crash loop, payments-api · payments, since 21:14, High confidence"
        guard chat.debugVerdictLines == [wantVerdict] else { return "the verdict lines are \(chat.debugVerdictLines)" }
        let texts = chat.debugViews(of: NSTextField.self).map(\.stringValue)
        guard !texts.contains(where: { $0.contains("severity:") || $0.contains("pg-driver 9?") }) else {
            return "a verdict or follow-up block was rendered as text"
        }
        guard !texts.contains("FINDING"), texts.contains("RECOMMENDED NEXT ACTION") else {
            return "under a verdict the Finding keeps its kicker, or the recommendation lost its own"
        }

        // The timeline: commands 2 and 3, not the warm-up's 1, with times.
        let rows = chat.debugTimelineRows
        guard rows.map(\.entry.number) == [2, 3], rows.map(\.debugCommandText) == commands else {
            return "the timeline lists \(rows.map(\.debugCommandText))"
        }
        let clock = try? NSRegularExpression(pattern: #"^\d\d:\d\d:\d\d \u00B7 \d+\.\ds$"#)
        for row in rows {
            let caption = row.debugCaptionText
            guard clock?.firstMatch(in: caption, range: NSRange(caption.startIndex..., in: caption)) != nil else {
                return "a timeline caption reads \"\(caption)\""
            }
        }
        let folds = chat.debugFolds
        guard let timeline = folds.first(where: { $0.key.hasSuffix(".timeline") }),
              let evidence = folds.first(where: { $0.key.hasSuffix(".evidence") }),
              let steps = folds.first(where: { $0.key.contains(".steps.") }), folds.count == 3 else {
            return "the card has folds \(folds.keys.sorted())"
        }
        guard timeline.value.hidden.allSatisfy(\.isHidden), evidence.value.hidden.count == 1,
              evidence.value.hidden.allSatisfy(\.isHidden), steps.value.hidden.count == 2,
              steps.value.hidden.allSatisfy(\.isHidden) else {
            return "the folds do not start folded: evidence \(evidence.value.hidden.count), steps \(steps.value.hidden.count)"
        }
        guard evidence.value.toggle.title == "Show 1 more claim", steps.value.toggle.title == "Show 2 more steps",
              chat.debugEvidenceViews.prefix(4).allSatisfy({ !$0.isHidden }) else {
            return "the toggles read \(evidence.value.toggle.title) and \(steps.value.toggle.title)"
        }
        guard chat.debugEvidenceViews.map(\.debugCallText).last == "call 3 \u{00B7} \(commands[1])" else {
            return "the last citation says \(chat.debugEvidenceViews.map(\.debugCallText))"
        }
        // Copy all moved into "Do this next": still exactly one.
        guard chat.debugCopyAllButtons.count == 1 else { return "the answer has \(chat.debugCopyAllButtons.count) Copy all" }

        // A pin pointing at the folded claim opens the fold.
        guard chat.revealEvidence(number: 3), !evidence.value.hidden[0].isHidden,
              evidence.value.toggle.title == "Show fewer" else { return "a pin did not open the evidence fold" }
        // A rebuild (a resize) keeps what the captain opened.
        chat.setCardWidth(300.5)
        guard let reopened = chat.debugFolds.first(where: { $0.key.hasSuffix(".evidence") }),
              !reopened.value.hidden[0].isHidden, chat.debugTimelineRows.count == 2 else {
            return "a rebuild folded the evidence again"
        }

        // Show output: the timeline opens, then the whole command shows.
        chat.debugFolds.first(where: { $0.key.hasSuffix(".timeline") })?.value.toggle.performClick(nil)
        guard let row = chat.debugTimelineRows.last, !row.isHidden else { return "the timeline did not open" }
        row.showButton.performClick(nil)
        guard chat.activeEvidence?.outcome == .inTerminal, let highlight = trail.highlight, highlight.quote == nil,
              row.debugNoteText == SRELeadEvidenceCitationView.showingNote, row.backButton.isHidden == false else {
            return "Show output left \(String(describing: chat.activeEvidence)), note \(row.debugNoteText ?? "none")"
        }
        row.backButton.performClick(nil)
        guard trail.highlight == nil, chat.activeEvidence == nil, row.debugNoteText == nil else {
            return "Back to answer did not end Show output"
        }

        // The chips are the answer's own questions, and a click asks one.
        guard chat.debugChipTitles == incidentFollowUps else { return "the chips are \(chat.debugChipTitles)" }
        chat.debugClickChip(1)
        guard chat.debugMessageTexts().last == incidentFollowUps[1], chat.debugIsWorking else {
            return "a follow-up chip did not ask: \(chat.debugMessageTexts().suffix(2))"
        }
        _ = waitUntil { !chat.debugIsWorking }
        return nil
    }

    /// The card's rows stay inside the answer's width, in the narrowest pane,
    /// the default one and a half-point width.
    @MainActor
    private static func test_theIncidentCardFitsAtEveryWidth() -> String? {
        for width in [CGFloat(288), 368, 300.5] {
            let store = SRELeadEvidenceStore()
            store.record(command: "kubectl get pods -n payments -l app=payments-api -o wide", output: incidentPodLine,
                         startMarker: "S1", endMarker: "E1", startedAt: Date(), duration: 0.9)
            store.record(command: "kubectl logs deploy/payments-api -n payments --previous --timestamps",
                         output: evidenceQuote, startMarker: "S2", endMarker: "E2", startedAt: Date(), duration: 1.4)
            let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 2400))
            let chat = SRELeadChatView(frame: host.bounds)
            chat.evidenceStore = store
            chat.setCardWidth(width)
            host.addSubview(chat)
            NSLayoutConstraint.activate([
                chat.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                chat.topAnchor.constraint(equalTo: host.topAnchor),
                chat.widthAnchor.constraint(equalToConstant: width),
                chat.heightAnchor.constraint(equalToConstant: 2400),
            ])
            var answer = SRELeadMessage(role: .assistant, text: incidentReply(), elapsed: 18)
            answer.commandNumbers = [1, 2]
            chat.append(answer)
            chat.debugFolds.values.forEach { $0.toggle.performClick(nil) }
            host.layoutSubtreeIfNeeded()
            let label = "at \(width)pt"
            let limit = chat.answerTextWidth + 0.5
            guard chat.debugEvidenceViews.count == 5, chat.debugTimelineRows.count == 2 else {
                return "\(label) the card has \(chat.debugEvidenceViews.count) citations, \(chat.debugTimelineRows.count) runs"
            }
            for row in chat.debugEvidenceViews {
                let call = row.debugCallFrame, show = row.debugShowFrame
                guard row.bounds.width <= limit, call.maxX <= row.bounds.width + 0.5, show.maxX <= row.bounds.width + 0.5,
                      call.width > 1 else { return "\(label) a citation's call \(call) or Show \(show) overflows" }
                guard !row.debugFooterIsOneLine || call.maxX <= show.minX + 0.5 else {
                    return "\(label) the call \(call) runs under Show in terminal \(show)"
                }
            }
            for row in chat.debugTimelineRows {
                let pin = row.debugPinFrame, command = row.debugCommandFrame, show = row.debugShowFrame
                guard row.bounds.width <= limit, pin.maxX <= command.minX, command.maxX <= row.bounds.width + 0.5,
                      show.maxX <= row.bounds.width + 0.5, command.width > 40 else {
                    return "\(label) a timeline row's pin \(pin), command \(command) or Show \(show) do not fit \(row.bounds.width)"
                }
            }
            let circles = chat.debugViews(of: SRELeadNumberCircle.self)
            let capsules = chat.debugViews(of: SRELeadCapsuleLabel.self)
            guard circles.count == 7, capsules.count == 2,
                  capsules.allSatisfy({ $0.bounds.width <= limit && $0.bounds.height >= 14 }) else {
                return "\(label) \(circles.count) number circles and capsules \(capsules.map(\.bounds))"
            }
            guard circles.allSatisfy({ abs($0.bounds.width - $0.bounds.height) < 0.5 }) else {
                return "\(label) a number circle is not round: \(circles.map(\.bounds))"
            }
            // Each section kicker gets its whole word, and a note gives way.
            let fields = chat.debugViews(of: NSTextField.self)
            let kickers = [SRELeadChatView.evidenceKicker, SRELeadChatView.stepsKicker].map { $0.uppercased() }
            for kicker in fields where kickers.contains(kicker.stringValue) {
                let shown = kicker.alignmentRect(forFrame: kicker.frame).width
                let need = kicker.attributedStringValue.size().width
                guard shown + 0.5 >= need else {
                    return "\(label) the \(kicker.stringValue) kicker is \(shown)pt for \(need)pt of text - it is cut off"
                }
            }
            guard fields.filter({ kickers.contains($0.stringValue) }).count == 2 else {
                return "\(label) the card is missing a section kicker"
            }
        }
        return nil
    }
}

#endif
