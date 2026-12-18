// Grand Line - native macOS app.
//
// Permanent, dependency-free self-test for `SRELeadMarkdown.parse` - same
// "env-var-gated, run and read the result" convention as
// `SRELeadBridgeSelfTest.swift` (see that file's header and the AGENTS.md
// "Verifying native UI bugs without a real screenshot" bullet for why this
// project has no `swift test` story). Run with:
//
//   swift build && FM_RUN_SRE_LEAD_MARKDOWN_TESTS=1 .build/debug/GrandLine; echo $?
//
// Phase 2 of the SRE Lead redesign (`fm/grandline-sre-lead-phase2`) added
// `commandCases` below: which text is a command, its tag, Copy all's text, the
// one-line paste rule and a source guard on the Send path - all pure, so they
// run in CI's blocking headless lane.
//
// Covers the parsing half of the reply-structure/rendering fix
// (`fm/cockpit-sre-lead-reply-formatting`): bold, inline code, bullet
// lists, fenced code blocks, and the two labeled callout paragraphs
// (`**Finding:**` / `**Recommended next action:**`) `SRELead.persona` is
// instructed to produce. The rendering half (block -> NSView, theme
// colors) has no equivalent here - it was verified with a temporary
// env-gated geometry probe per the same AGENTS.md convention, reverted
// before commit; see this task's PR description for that transcript.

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

import Foundation
import SwiftTerm

enum SRELeadMarkdownSelfTest {

    static func run() -> Bool {
        let cases: [(String, () -> String?)] = [
            ("boldAndInlineCodeInAParagraph", test_boldAndInlineCodeInAParagraph),
            ("bulletListBecomesOneBlockWithSeparateItems", test_bulletListBecomesOneBlockWithSeparateItems),
            ("fencedCodeBlockIsPreserved", test_fencedCodeBlockIsPreserved),
            ("findingCalloutIsRecognizedAndLabelStripped", test_findingCalloutIsRecognizedAndLabelStripped),
            ("recommendationCalloutIsRecognized", test_recommendationCalloutIsRecognized),
            ("ordinaryBoldTextIsNotMistakenForACallout", test_ordinaryBoldTextIsNotMistakenForACallout),
            ("fullReplyProducesFindingThenEvidenceThenRecommendation", test_fullReplyProducesFindingThenEvidenceThenRecommendation),
        ] + commandCases + evidenceCases

        var failures = 0
        for (name, testCase) in cases {
            if let failure = testCase() {
                print("FAIL \(name): \(failure)")
                failures += 1
            } else {
                print("PASS \(name)")
            }
        }
        print(failures == 0 ? "SRELeadMarkdownSelfTest: all \(cases.count) cases passed" : "SRELeadMarkdownSelfTest: \(failures)/\(cases.count) cases FAILED")
        return failures == 0
    }

    // MARK: Cases - each returns `nil` on success, or a failure message.

    private static func test_boldAndInlineCodeInAParagraph() -> String? {
        let blocks = SRELeadMarkdown.parse("The pod `api-1` is **crashlooping**.")
        guard blocks.count == 1, case .paragraph(let runs) = blocks[0] else { return "expected one paragraph block, got \(blocks)" }
        guard runs.contains(where: { $0.code && $0.text == "api-1" }) else { return "no code run for api-1: \(runs)" }
        guard runs.contains(where: { $0.bold && $0.text == "crashlooping" }) else { return "no bold run for crashlooping: \(runs)" }
        return nil
    }

    private static func test_bulletListBecomesOneBlockWithSeparateItems() -> String? {
        let blocks = SRELeadMarkdown.parse("- pod a is fine\n- pod b is crashing\n- pod c is pending")
        guard blocks.count == 1, case .bulletList(let items) = blocks[0] else { return "expected one bulletList block, got \(blocks)" }
        guard items.count == 3 else { return "expected 3 items, got \(items.count)" }
        guard items[1].map(\.text).joined().contains("crashing") else { return "item 2 text wrong: \(items[1])" }
        return nil
    }

    private static func test_fencedCodeBlockIsPreserved() -> String? {
        let text = "Before.\n\n```\nkubectl get pods\nNAME   READY\n```\n\nAfter."
        let blocks = SRELeadMarkdown.parse(text)
        guard blocks.count == 3 else { return "expected 3 blocks, got \(blocks.count): \(blocks)" }
        guard case .codeBlock(let code, _) = blocks[1] else { return "middle block is not code: \(blocks[1])" }
        guard code.contains("kubectl get pods") else { return "code block missing content: \(code)" }
        return nil
    }

    private static func test_findingCalloutIsRecognizedAndLabelStripped() -> String? {
        let blocks = SRELeadMarkdown.parse("**Finding:** three pods are crashlooping in `payments`.")
        guard blocks.count == 1, case .callout(let kind, let runs) = blocks[0] else { return "expected one callout block, got \(blocks)" }
        guard kind == .finding else { return "expected .finding, got \(kind)" }
        let joined = runs.map(\.text).joined()
        guard joined.hasPrefix("three pods"), !joined.contains("Finding:") else { return "label not stripped cleanly: \(joined)" }
        return nil
    }

    private static func test_recommendationCalloutIsRecognized() -> String? {
        let blocks = SRELeadMarkdown.parse("**Recommended next action:** restart the `payments` deployment.")
        guard blocks.count == 1, case .callout(let kind, _) = blocks[0] else { return "expected one callout block, got \(blocks)" }
        guard kind == .recommendation else { return "expected .recommendation, got \(kind)" }
        return nil
    }

    private static func test_ordinaryBoldTextIsNotMistakenForACallout() -> String? {
        let blocks = SRELeadMarkdown.parse("**Note:** this is just emphasis, not a callout label.")
        guard blocks.count == 1, case .paragraph = blocks[0] else { return "expected a plain paragraph, got \(blocks)" }
        return nil
    }

    private static func test_fullReplyProducesFindingThenEvidenceThenRecommendation() -> String? {
        let text = """
        **Finding:** the `payments-7c9` deployment has 2 of 3 pods crashlooping with OOMKilled.

        - payments-7c9-abcde: OOMKilled 4 times in the last hour
        - payments-7c9-fghij: OOMKilled 3 times in the last hour

        **Recommended next action:** raise the memory limit on the `payments` deployment and redeploy.
        """
        let blocks = SRELeadMarkdown.parse(text)
        guard blocks.count == 3 else { return "expected 3 blocks, got \(blocks.count): \(blocks)" }
        guard case .callout(.finding, _) = blocks[0] else { return "block 0 not a finding callout: \(blocks[0])" }
        guard case .bulletList(let items) = blocks[1], items.count == 2 else { return "block 1 not a 2-item list: \(blocks[1])" }
        guard case .callout(.recommendation, _) = blocks[2] else { return "block 2 not a recommendation callout: \(blocks[2])" }
        return nil
    }

    // MARK: Phase 2 - command blocks

    static let commandCases: [(String, () -> String?)] = [
        ("aFencedShellBlockBecomesOneCommandPerLine", test_aFencedShellBlockBecomesOneCommandPerLine),
        ("outputYamlAndLoopsStayCodeBlocks", test_outputYamlAndLoopsStayCodeBlocks),
        ("theStepsBlockGivesTitledCommandsInOrder", test_theStepsBlockGivesTitledCommandsInOrder),
        ("inlineCommandsAreLiftedAndResourceNamesAreNot", test_inlineCommandsAreLiftedAndResourceNamesAreNot),
        ("theTagComesFromTheClassifierNotTheModel", test_theTagComesFromTheClassifierNotTheModel),
        ("copyAllIsEachCommandOnceInOrderOnePerLine", test_copyAllIsEachCommandOnceInOrderOnePerLine),
        ("sendPastesOneLineAndNeverAReturn", test_sendPastesOneLineAndNeverAReturn),
        ("sendIsOnlyForAShellAtItsPrompt", test_sendIsOnlyForAShellAtItsPrompt),
        ("theSendPathWritesOnlyThePreparedLine", test_theSendPathWritesOnlyThePreparedLine),
        ("thePersonasExampleParsesAsSteps", test_thePersonasExampleParsesAsSteps),
    ]

    private static func plan(_ text: String) -> SRELeadCommandPlan {
        SRELeadCommands.plan(for: SRELeadMarkdown.parse(text))
    }

    private static func test_aFencedShellBlockBecomesOneCommandPerLine() -> String? {
        let text = "Check these:\n\n```sh\nkubectl get pods -n payments\n$ kubectl describe pod payments-api-7c9 -n payments\n\n# a comment\nkubectl logs deploy/payments-api -n payments \\\n  --since=10m\n```"
        let blocks = SRELeadMarkdown.parse(text)
        guard blocks.count == 2, case .codeBlock(_, let language) = blocks[1], language == "sh" else {
            return "the fence's language did not survive parsing: \(blocks)"
        }
        guard case .replace(let commands, let steps)? = SRELeadCommands.plan(for: blocks).placements[1] else {
            return "the shell block was not turned into commands"
        }
        let texts = commands.map(\.text)
        let want = ["kubectl get pods -n payments",
                    "kubectl describe pod payments-api-7c9 -n payments",
                    "kubectl logs deploy/payments-api -n payments --since=10m"]
        guard texts == want, !steps else { return "commands \(texts), steps \(steps); want \(want)" }
        return nil
    }

    private static func test_outputYamlAndLoopsStayCodeBlocks() -> String? {
        let output = "```\nNAME              READY   STATUS\npayments-api-7c9  0/1     CrashLoopBackOff\n```"
        let yaml = "```yaml\nkubectl get pods\nkubectl get nodes\n```"
        let loop = "```bash\nkubectl get pods -n payments\nfor p in a b; do kubectl logs $p; done\n```"
        let mixed = "```\nkubectl get pods\nNAME READY\n```"
        for (name, text) in [("output", output), ("yaml", yaml), ("loop", loop), ("mixed", mixed)] {
            let found = plan(text)
            guard found.placements.isEmpty, found.commands.isEmpty else {
                return "the \(name) block became commands: \(found.commands.map(\.text))"
            }
        }
        // The discriminating case: the same lines under a shell fence do.
        guard plan("```bash\nkubectl get pods\nkubectl get nodes\n```").commands.count == 2 else {
            return "a plain shell block of two commands found none, so the cases above prove nothing"
        }
        return nil
    }

    private static func test_theStepsBlockGivesTitledCommandsInOrder() -> String? {
        let text = """
        **Finding:** `payments-api` crash-loops on `sslmode=prefer` after the 2.14.0 upgrade.

        **Recommended next action:** roll back with `kubectl rollout undo deployment/payments-api -n payments`.

        ```sre-steps
        # Check the rollout history
        kubectl rollout history deployment/payments-api -n payments
        # Roll back to revision 41
        kubectl rollout undo deployment/payments-api -n payments --to-revision=41
        kubectl get pods -n payments -w
        ```
        """
        let found = plan(text)
        guard case .replace(let commands, let steps)? = found.placements[2], steps else {
            return "the sre-steps block is not a steps placement: \(found.placements)"
        }
        let pairs = commands.map { "\($0.title ?? "-")|\($0.text)" }
        let want = ["Check the rollout history|kubectl rollout history deployment/payments-api -n payments",
                    "Roll back to revision 41|kubectl rollout undo deployment/payments-api -n payments --to-revision=41",
                    "-|kubectl get pods -n payments -w"]
        guard pairs == want else { return "steps \(pairs), want \(want)" }
        // With steps present, the recommendation's inline command is not lifted
        // a second time: the steps are the list.
        guard found.placements[1] == nil else { return "an inline command was lifted although the answer has steps" }
        return nil
    }

    private static func test_inlineCommandsAreLiftedAndResourceNamesAreNot() -> String? {
        let text = """
        **Recommended next action:** roll back with `kubectl rollout undo deployment/payments-api -n payments`, then pin `pg-driver` and re-run `kubectl` against `payments`. Run `sudo journalctl -u kubelet --since today` on the node.

        - `kubectl get events -n payments` shows the restarts
        - the same again: `kubectl get events -n payments`

        ```
        kubectl get pods -n payments
        ```

        And `kubectl get pods -n payments` once more.
        """
        let found = plan(text)
        guard case .after(let lifted)? = found.placements[0] else { return "the callout's commands were not lifted: \(found.placements)" }
        let liftedTexts = lifted.map(\.text)
        guard liftedTexts == ["kubectl rollout undo deployment/payments-api -n payments",
                              "sudo journalctl -u kubelet --since today"] else {
            return "lifted \(liftedTexts) - a resource name or a bare `kubectl` grew a block, or a command was missed"
        }
        guard case .after(let fromList)? = found.placements[1], fromList.map(\.text) == ["kubectl get events -n payments"] else {
            return "the list's repeated command was not lifted exactly once: \(String(describing: found.placements[1]))"
        }
        guard found.placements[3] == nil else { return "an inline copy of a fenced command was lifted again" }
        guard found.commands.count == 4 else { return "the answer shows \(found.commands.map(\.text)), want four distinct commands" }
        return nil
    }

    private static func test_theTagComesFromTheClassifierNotTheModel() -> String? {
        let read = SRELeadCommand(text: "kubectl get pods -n payments")
        guard read.isReadOnly, read.tagText == SRELeadCommand.readOnlyTag, read.risk.tint == .good else {
            return "kubectl get reads \(read.tagText) (\(read.risk))"
        }
        let rollback = SRELeadCommand(text: "kubectl rollout undo deployment/payments-api -n payments")
        guard !rollback.isReadOnly, rollback.tagText == SRELeadCommand.changesTag else {
            return "a rollback reads \(rollback.tagText)"
        }
        // A step the model titled "read-only" is still tagged from its text.
        let steps = SRELeadCommands.steps(in: "# read-only, safe\nkubectl delete pod payments-api-7c9 -n payments")
        guard steps.count == 1, steps[0].risk == .destructive, steps[0].tagText == SRELeadCommand.changesTag else {
            return "the model's own label decided the tag: \(steps)"
        }
        return nil
    }

    private static func test_copyAllIsEachCommandOnceInOrderOnePerLine() -> String? {
        let text = """
        First `kubectl get nodes`.

        ```sh
        kubectl describe deployment payments-api -n payments
        kubectl get pods -n payments
        kubectl describe deployment payments-api -n payments
        ```

        Then `kubectl get nodes` again.
        """
        let found = plan(text)
        let want = "kubectl get nodes\nkubectl describe deployment payments-api -n payments\nkubectl get pods -n payments"
        guard found.copyAllText == want else { return "Copy all is \(found.copyAllText.debugDescription), want \(want.debugDescription)" }
        guard !found.copyAllText.hasSuffix("\n") else { return "Copy all ends in a newline, which a paste would run" }
        return nil
    }

    private static func test_sendPastesOneLineAndNeverAReturn() -> String? {
        let command = "kubectl get pods -n payments"
        // The fixture's own claim: SwiftTerm's sequences are the ones spelled here.
        guard SRELeadSendToTerminal.bracketedPasteStart == EscapeSequences.bracketedPasteStart,
              SRELeadSendToTerminal.bracketedPasteEnd == EscapeSequences.bracketedPasteEnd else {
            return "the bracketed paste bytes disagree with SwiftTerm's"
        }
        guard let wrapped = SRELeadSendToTerminal.pasteBytes(for: command, bracketedPaste: true),
              wrapped == SRELeadSendToTerminal.bracketedPasteStart + Array(command.utf8) + SRELeadSendToTerminal.bracketedPasteEnd else {
            return "with bracketed paste on, the line is not wrapped exactly once"
        }
        guard SRELeadSendToTerminal.pasteBytes(for: command + "\n", bracketedPaste: false) == Array(command.utf8) else {
            return "a trailing newline reached the paste"
        }
        let refused = ["kubectl get pods\nkubectl delete pod x", "kubectl get pods\r\nrm -rf /", "kubectl get pods\rrm",
                       "kubectl get pods\u{0F}", "kubectl get pods\u{1B}[201~rm -rf /", "kubectl get pods \u{202E}sdop",
                       "kubectl get pods\u{2028}rm", "   "]
        for text in refused {
            if let bytes = SRELeadSendToTerminal.pasteBytes(for: text, bracketedPaste: true) {
                return "\(text.debugDescription) was pasted as \(bytes)"
            }
        }
        for text in [command, "echo done; kubectl get pods", "kubectl get pods\n"] {
            for bracketed in [true, false] {
                guard let bytes = SRELeadSendToTerminal.pasteBytes(for: text, bracketedPaste: bracketed) else {
                    return "\(text.debugDescription) was refused"
                }
                guard !bytes.contains(13), !bytes.contains(10) else { return "\(text.debugDescription) pastes a Return" }
            }
        }
        return nil
    }

    private static func test_sendIsOnlyForAShellAtItsPrompt() -> String? {
        typealias Send = SRELeadSendToTerminal
        let command = "kubectl get pods -n payments"
        func at(_ name: String?, bracketed: Bool = false, turn: Bool = false, text: String = command) -> Send.Availability {
            Send.availability(command: text, terminal: Send.TerminalState(foregroundProcess: name, bracketedPaste: bracketed),
                              turnRunning: turn)
        }
        let table: [(String, Send.Availability, Send.Availability)] = [
            ("zsh", at("zsh"), .ready),
            ("login zsh", at("-zsh"), .ready),
            ("bash", at("bash", bracketed: true), .ready),
            ("vim", at("vim", bracketed: true), .notAShell("vim")),
            ("kubectl logs -f", at("kubectl"), .notAShell("kubectl")),
            ("nothing", at(nil), .notAShell(nil)),
            ("ssh at a prompt", at("ssh", bracketed: true), .ready),
            ("ssh busy or old shell", at("ssh"), .remoteNotAtPrompt),
            ("a turn running", at("zsh", turn: true), .turnRunning),
            ("two lines", at("zsh", text: "kubectl get pods\nkubectl get nodes"), .notOneLine),
        ]
        for (name, got, want) in table where got != want {
            return "\(name): \(got), want \(want)"
        }
        guard Send.Availability.ready.reason == nil,
              [Send.Availability.notOneLine, .turnRunning, .notAShell("vim"), .notAShell(nil), .remoteNotAtPrompt, .locked]
                .allSatisfy({ $0.reason?.isEmpty == false }) else {
            return "a refusal has no reason to show"
        }
        return nil
    }

    /// The persona and the parser agree: the example block the persona shows
    /// the model is fenced with the parser's own info string, and parses into
    /// titled steps.
    private static func test_thePersonasExampleParsesAsSteps() -> String? {
        let fence = "```" + SRELeadCommands.stepsLanguage
        guard let start = SRELead.persona.range(of: fence) else {
            return "the persona no longer shows a \(fence) block, so SRE Lead will not write one"
        }
        guard let end = SRELead.persona.range(of: "```", range: start.upperBound..<SRELead.persona.endIndex) else {
            return "the persona's example block is not closed"
        }
        let example = String(SRELead.persona[start.lowerBound..<end.upperBound])
        guard case .replace(let steps, true)? = plan(example).placements[0], steps.count == 2,
              steps.allSatisfy({ $0.title != nil }) else {
            return "the persona's example does not parse as two titled steps: \(plan(example).placements)"
        }
        return nil
    }

    /// The Send path's two halves write only what `pasteBytes` built: the
    /// terminal method sends its bytes and nothing else, and the controller
    /// reaches it only through `pasteBytes`, then hands the keyboard over.
    private static func test_theSendPathWritesOnlyThePreparedLine() -> String? {
        guard let dir = SelfTestSources.appSourceDirectory() else {
            print("  SKIP theSendPathWritesOnlyThePreparedLine: the app's sources are not next to this binary")
            return nil
        }
        func body(of function: String, in file: String) -> String? {
            guard let source = try? String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8),
                  let start = source.range(of: function) else { return nil }
            var depth = 0
            var opened = false
            var end = source.endIndex
            for index in source[start.upperBound...].indices {
                let ch = source[index]
                if ch == "{" { depth += 1; opened = true }
                if ch == "}" { depth -= 1 }
                if opened && depth == 0 { end = source.index(after: index); break }
            }
            return String(source[start.lowerBound..<end])
        }
        guard let paste = body(of: "func pasteCommandLine(", in: "CockpitTerminalView.swift") else {
            return "CockpitTerminalView.pasteCommandLine is gone - the guard is blind"
        }
        guard paste.contains("send(data: bytes[0...])") else { return "pasteCommandLine no longer sends the bytes it was given" }
        for banned in ["\\r", "\\n", "send(txt:", "+ [", "append(1"] where paste.contains(banned) {
            return "pasteCommandLine contains \(banned) - it may only write the prepared line"
        }
        guard let send = body(of: "func sendSRELeadCommand(", in: "ConsoleController+SRELeadCommands.swift") else {
            return "ConsoleController.sendSRELeadCommand is gone - the guard is blind"
        }
        for needed in ["SRELeadSendToTerminal.pasteBytes(", "pasteCommandLine(bytes)", "focusTerminal(of: tab)"] where !send.contains(needed) {
            return "sendSRELeadCommand no longer calls \(needed)"
        }
        for banned in ["send(txt:", "sendCommand(", "\\r", "\\n", "send(data:"] where send.contains(banned) {
            return "sendSRELeadCommand writes to the terminal another way (\(banned))"
        }
        return nil
    }
}

#endif
