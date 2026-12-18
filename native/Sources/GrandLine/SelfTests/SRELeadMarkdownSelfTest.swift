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

import AppKit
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
        ] + commandCases + evidenceCases + incidentCases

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

// MARK: - SRELeadEvidenceCases
//
// Phase 3 of the SRE Lead redesign (`fm/grandline-sre-lead-phase3`): the
// evidence trail's headless cases, run as part of
// `FM_RUN_SRE_LEAD_MARKDOWN_TESTS` (CI's blocking lane). Everything here is a
// pure function or a real SwiftTerm `Terminal` with no view: the citation
// grammar, the quote check, the store's caps, what a row says, the marker
// hiding, finding an anchor again after trimming and a reflow, and the
// overlay's row arithmetic.

extension SRELeadMarkdownSelfTest {

    static let evidenceCases: [(String, () -> String?)] = [
        ("citationsParseIntoClaimsAndQuotes", test_citationsParseIntoClaimsAndQuotes),
        ("quotesAreCheckedAgainstWhatTheCommandPrinted", test_quotesAreCheckedAgainstWhatTheCommandPrinted),
        ("theStoreKeepsItsCapsAndDropsTheOldestFirst", test_theStoreKeepsItsCapsAndDropsTheOldestFirst),
        ("onlyAFoundQuoteReadsAsGoodNews", test_onlyAFoundQuoteReadsAsGoodNews),
        ("markerRowsAreHiddenAndTheWrapperFaded", test_markerRowsAreHiddenAndTheWrapperFaded),
        ("theHighlighterHidesMarkersOnceAskedAndKeepsKeywordsOff", test_theHighlighterHidesMarkers),
        ("anchorsAreFoundAgainAfterAReflowAndLostAfterTrimming", test_anchorsSurviveReflowNotTrimming),
        ("theOverlayMapsRowsToTheRightRectangles", test_theOverlayMapsRowsToTheRightRectangles),
        ("theExcerptKeepsTheChosenContext", test_theExcerptKeepsTheChosenContext),
        ("thePersonasEvidenceExampleParsesAndCites", test_thePersonasEvidenceExampleParsesAndCites),
    ]

    // MARK: Parsing

    private static func test_citationsParseIntoClaimsAndQuotes() -> String? {
        let block = """
        # payments-api crash-loops on sslmode=prefer
        [2] FATAL: unsupported sslmode "prefer"
          [12]   `Back-off restarting failed container`
        # A claim with nothing cited
        just prose, ignored
        # The upgrade moved the driver
        [3] "pg-driver 9.0.2"
        [0] not a number SRE Lead issues
        [x] not a number at all
        [4]
        """
        let claims = SRELeadEvidence.claims(in: block)
        guard claims.count == 2 else { return "want 2 claims (the uncited one dropped), got \(claims)" }
        guard claims[0].text == "payments-api crash-loops on sslmode=prefer",
              claims[0].citations == [SRELeadCitation(number: 2, quote: "FATAL: unsupported sslmode \"prefer\""),
                                      SRELeadCitation(number: 12, quote: "Back-off restarting failed container")]
        else { return "first claim parsed as \(claims[0])" }
        guard claims[1].citations == [SRELeadCitation(number: 3, quote: "pg-driver 9.0.2")] else {
            return "the second claim kept a bad citation or lost its unwrapped quote: \(claims[1])"
        }
        return nil
    }

    // MARK: Checking

    private static func store(_ outputs: [(command: String, output: String)]) -> SRELeadEvidenceStore {
        let store = SRELeadEvidenceStore()
        for (index, item) in outputs.enumerated() {
            store.record(command: item.command, output: item.output,
                         startMarker: "SRE_LEAD_START_\(index)", endMarker: "SRE_LEAD_END_\(index)")
        }
        return store
    }

    private static func test_quotesAreCheckedAgainstWhatTheCommandPrinted() -> String? {
        let output = """
        NAME                READY   STATUS             RESTARTS
        payments-api-7c9    0/1     CrashLoopBackOff   14
        FATAL: unsupported sslmode "prefer" (pg-driver 9.0.2 removed it in favour of sslmode=requi
        re)
        """
        let kept = store([("kubectl get pods -n payments", output)])
        let cases: [(SRELeadCitation, SRELeadQuoteCheck)] = [
            (SRELeadCitation(number: 1, quote: "payments-api-7c9 0/1 CrashLoopBackOff"), .found(line: 1, span: 1)),
            (SRELeadCitation(number: 1, quote: "FATAL: unsupported sslmode \"prefer\""), .found(line: 2, span: 1)),
            // The terminal wrapped this line, so it spans two rows.
            (SRELeadCitation(number: 1, quote: "in favour of sslmode=require)"), .found(line: 2, span: 2)),
            (SRELeadCitation(number: 1, quote: "crashloopbackoff"), .notFound),
            (SRELeadCitation(number: 1, quote: "OOMKilled by the kernel"), .notFound),
            (SRELeadCitation(number: 1, quote: "14"), .tooShort),
            (SRELeadCitation(number: 2, quote: "anything at all"), .unknownCommand),
        ]
        for (citation, want) in cases {
            let got = SRELeadEvidence.check(citation, in: kept)
            guard got == want else { return "\"\(citation.quote)\" in [\(citation.number)] checked as \(got), want \(want)" }
        }
        guard SRELeadEvidence.check(SRELeadCitation(number: 1, quote: "abcd"), in: nil) == .unknownCommand else {
            return "a conversation with no store still found a command"
        }
        return nil
    }

    private static func test_theStoreKeepsItsCapsAndDropsTheOldestFirst() -> String? {
        let long = (1...500).map { "row \($0)" }.joined(separator: "\n")
        let capped = SRELeadEvidenceStore.capped(long)
        guard capped.lines.count == SRELeadEvidenceStore.lineCap, capped.truncated, capped.lines.first == "row 1" else {
            return "a 500-row output kept \(capped.lines.count) rows, truncated \(capped.truncated)"
        }
        let wide = String(repeating: "x", count: SRELeadEvidenceStore.byteCap * 2)
        let bytes = SRELeadEvidenceStore.capped("header\n" + wide)
        let kept = bytes.lines.reduce(0) { $0 + $1.utf8.count + 1 }
        guard bytes.truncated, kept <= SRELeadEvidenceStore.byteCap, bytes.lines.count == 2 else {
            return "a 128KB line kept \(kept) bytes in \(bytes.lines.count) rows, truncated \(bytes.truncated)"
        }
        guard !SRELeadEvidenceStore.capped("a\nb").truncated else { return "a small output read as truncated" }

        let truncatedStore = store([("kubectl logs x", long)])
        guard SRELeadEvidence.check(SRELeadCitation(number: 1, quote: "row 499"), in: truncatedStore)
                == .notInKeptPart else { return "a quote past the kept rows read as not found rather than unknown" }

        // Forty commands of ~64KB each is ~2.5MB: the oldest go, the newest stay.
        let big = (1...300).map { _ in String(repeating: "y", count: 200) }.joined(separator: "\n")
        let many = SRELeadEvidenceStore()
        for index in 1...40 {
            let number = many.record(command: "kubectl get pods \(index)", output: big,
                                     startMarker: "S\(index)", endMarker: "E\(index)")
            guard number == index else { return "command \(index) was numbered \(number)" }
        }
        guard many.totalBytes <= SRELeadEvidenceStore.totalByteCap else { return "the store holds \(many.totalBytes) bytes" }
        guard case .kept = many.lookup(40), case .dropped = many.lookup(1), case .unknown = many.lookup(41) else {
            return "after eviction: 40 \(many.lookup(40)), 1 \(many.lookup(1)), 41 \(many.lookup(41))"
        }
        guard many.records.map(\.number) == Array(many.records.first!.number...40) else {
            return "eviction was not oldest-first: \(many.records.map(\.number))"
        }
        guard SRELeadEvidence.check(SRELeadCitation(number: 1, quote: "yyyy"), in: many) == .dropped else {
            return "a dropped command's quote did not say so"
        }
        // The newest is kept even when it alone is over the cap.
        let huge = SRELeadEvidenceStore()
        huge.record(command: "a", output: big, startMarker: "S", endMarker: "E")
        guard huge.records.count == 1 else { return "the only command was dropped" }
        return nil
    }

    private static func test_onlyAFoundQuoteReadsAsGoodNews() -> String? {
        let all: [SRELeadQuoteCheck] = [.found(line: 0, span: 1), .notFound, .notInKeptPart, .tooShort, .dropped,
                                        .unknownCommand]
        for check in all {
            let status = SRELeadEvidence.status(for: check, number: 2)
            guard (status.tint == .good) == check.isFound else {
                return "\(check) is tinted \(status.tint) - only a found quote may read as good"
            }
            guard status.text.contains("[2]") || check == .tooShort else { return "\(check) does not name the command" }
        }
        guard SRELeadEvidence.status(for: .notFound, number: 2).tint == .critical,
              SRELeadEvidence.status(for: .unknownCommand, number: 2).tint == .critical else {
            return "an invented quote or command is not marked critical"
        }
        guard !SRELeadEvidence.canShow(.dropped), !SRELeadEvidence.canShow(.unknownCommand),
              SRELeadEvidence.canShow(.notFound) else { return "Show in terminal is offered for the wrong states" }
        return nil
    }

    // MARK: Markers

    private static let markerID = "0123456789ABCDEF0123456789ABCDEF"

    private static func test_markerRowsAreHiddenAndTheWrapperFaded() -> String? {
        let start = SRELeadMarkerText.startPrefix + markerID
        let end = SRELeadMarkerText.endPrefix + markerID
        let row = Array((start + "                ").utf16)
        let hidden = SRELeadMarkerText.ranges(in: row)
        guard hidden.hidden == [0..<start.utf16.count], hidden.faded.isEmpty else {
            return "a marker row hid \(hidden.hidden) and faded \(hidden.faded)"
        }
        let typed = "$ echo \(start); kubectl get pods -n payments; echo \(end)"
        let ranges = SRELeadMarkerText.ranges(in: Array(typed.utf16))
        let faded = ranges.faded.map { String(typed.utf16[typed.utf16.index(typed.utf16.startIndex, offsetBy: $0.lowerBound)..<typed.utf16.index(typed.utf16.startIndex, offsetBy: $0.upperBound)]) ?? "" }
        guard ranges.hidden.isEmpty, faded == ["echo \(start); ", "; echo \(end)"] else {
            return "the typed line faded \(faded)"
        }
        for plain in ["kubectl get pods", "SRE_LEAD_START_123", "echo SRE_LEAD_START_\(markerID)x; ls", ""] {
            let found = SRELeadMarkerText.ranges(in: Array(plain.utf16))
            guard found.hidden.isEmpty, plain.hasPrefix("echo") || found.faded.isEmpty else {
                return "\"\(plain)\" was treated as a marker: \(found)"
            }
        }
        guard SRELeadMarkerText.isMarker("  \(end) "), !SRELeadMarkerText.isMarker("x\(end)") else {
            return "isMarker disagrees with the bridge's marker shape"
        }
        return nil
    }

    private static func test_theHighlighterHidesMarkers() -> String? {
        let theme = HelmTheme.dark
        var settings = KeywordHighlightSettings()
        settings.enabled = false
        let highlighter = TerminalKeywordHighlighter(settings: settings, theme: theme)
        guard !highlighter.highlightsEnabled else { return "the highlighter was on before SRE Lead asked" }
        let versionBefore = highlighter.highlightVersion
        highlighter.hideSRELeadMarkers()
        guard highlighter.highlightsEnabled, highlighter.highlightVersion != versionBefore else {
            return "hiding markers did not turn the hook on or repaint the cached rows"
        }
        let start = SRELeadMarkerText.startPrefix + markerID
        let marks = highlighter.highlights(forRow: Array((start + "   ").utf16))
        let background = TerminalKeywordHighlighter.terminalBackground(theme)
        guard marks.count == 1, marks[0].range == 0..<start.utf16.count,
              HelmContrast.components(marks[0].color) == HelmContrast.components(background) else {
            return "the marker row was painted \(marks) rather than in the terminal's background"
        }
        guard highlighter.highlights(forRow: Array("error: connection refused".utf16)).isEmpty else {
            return "keywords switched off in Settings came back once the markers were hidden"
        }
        let faded = highlighter.debugMarkerColors.faded
        guard HelmContrast.ratio(faded, background) > 1.2,
              HelmContrast.ratio(faded, background) < HelmContrast.ratio(HelmTheme.nsColor(theme.foregroundHex), background)
        else { return "the faded wrapper is invisible or as loud as the command" }
        return nil
    }

    // MARK: Anchors

    private static func feed(_ terminal: Terminal, _ lines: [String]) {
        terminal.feed(text: lines.joined(separator: "\r\n") + "\r\n")
    }

    private static func test_anchorsSurviveReflowNotTrimming() -> String? {
        // Wide enough that the typed line (about 140 columns) sits on one row.
        let terminal = TerminalResizeReflowSelfTest.makeTerminal(cols: 150, rows: 10, scrollback: 200)
        let start = SRELeadMarkerText.startPrefix + markerID
        let end = SRELeadMarkerText.endPrefix + markerID
        // 192 columns, so it wraps at 150: 113 dashes on its first row, 37 on its second.
        let wide = "FATAL: unsupported sslmode \"prefer\" " + String(repeating: "-", count: 150) + " tail"
        feed(terminal, (1...20).map { "earlier line \($0)" })
        feed(terminal, ["$ echo \(start); kubectl logs deploy/payments-api; echo \(end)", start,
                        "starting payments-api 2.14.0", wide, "exiting", end, "$"])
        let found = TerminalEvidenceAnchors.resolve([start, end], in: terminal)
        guard let startRow = found[start], let endRow = found[end], startRow < endRow else {
            return "the markers were not found: \(found)"
        }
        guard TerminalEvidenceAnchors.text(terminal, row: startRow - 1)?.contains("kubectl logs") == true,
              TerminalEvidenceAnchors.commandRow(above: startRow, marker: start, in: terminal) == startRow - 1 else {
            return "the typed command line was not found above the start marker"
        }
        guard let quote = TerminalEvidenceAnchors.locate(quote: "unsupported sslmode \"prefer\"", in: terminal,
                                                         between: startRow, and: endRow),
              quote == (startRow + 2)..<(startRow + 3) else { return "the quote was not located inside the command" }
        // 120 dashes are in neither row alone, only across the wrap.
        let acrossQuote = String(repeating: "-", count: 120) + " tail"
        guard let across = TerminalEvidenceAnchors.locate(quote: acrossQuote, in: terminal, between: startRow, and: endRow),
              across == (startRow + 2)..<(startRow + 4) else { return "a quote across the wrap was not found over two rows" }
        guard TerminalEvidenceAnchors.locate(quote: "not printed", in: terminal, between: startRow, and: endRow) == nil
        else { return "a quote that is not there was located" }

        // A reflow renumbers rows (the wide line takes three at 80); the text
        // finds them again.
        terminal.resize(cols: 80, rows: 10)
        let reflowed = TerminalEvidenceAnchors.resolve([start, end], in: terminal)
        guard let newStart = reflowed[start], let newEnd = reflowed[end], newEnd - newStart > endRow - startRow else {
            return "after a reflow to 80 columns the markers were \(reflowed), before \(startRow)..\(endRow)"
        }
        guard TerminalEvidenceAnchors.holds(start, at: newStart, in: terminal),
              !TerminalEvidenceAnchors.holds(start, at: newStart + 1, in: terminal) else {
            return "holds(_:at:) does not tell the marker row from its neighbour"
        }

        // Enough output to push the command out of a 200-row history.
        feed(terminal, (1...400).map { "later line \($0)" })
        guard TerminalEvidenceAnchors.resolve([start, end], in: terminal).isEmpty else {
            return "markers trimmed out of the history were still found"
        }
        guard terminal.buffer.totalLinesTrimmed > 0 else { return "the fixture never trimmed - the check is vacuous" }

        // The alternate screen is not the history.
        terminal.feed(text: "\u{1b}[?1049h")
        guard TerminalEvidenceAnchors.rows(of: terminal) == nil else { return "the alternate screen read as history" }
        terminal.feed(text: "\u{1b}[?1049l")
        return nil
    }

    private static func test_theOverlayMapsRowsToTheRightRectangles() -> String? {
        // A fractional cell height, as real fonts give, at two window heights.
        for (cell, height) in [(CGFloat(15.234375), CGFloat(400)), (CGFloat(17), CGFloat(393.5))] {
            let geometry = TerminalEvidenceGeometry(cellHeight: cell, boundsHeight: height, width: 500,
                                                    firstVisibleRow: 100, visibleRows: Int(height / cell))
            guard let top = geometry.rect(for: 100..<101),
                  abs(top.maxY - height) < 0.001, abs(top.height - cell) < 0.001 else {
                return "the first visible row is not against the top edge at \(cell)pt cells"
            }
            guard let third = geometry.rect(for: 102..<104), abs(third.maxY - (height - 2 * cell)) < 0.001,
                  abs(third.height - 2 * cell) < 0.001 else { return "rows 102-103 landed at \(String(describing: geometry.rect(for: 102..<104)))" }
            guard geometry.rect(for: 0..<100) == nil, geometry.rect(for: 1000..<1001) == nil else {
                return "an off-screen row produced a rectangle"
            }
            // Clipped to the screen.
            guard let clipped = geometry.rect(for: 90..<102), abs(clipped.height - 2 * cell) < 0.001 else {
                return "a run starting above the screen was not clipped"
            }
            let paint = geometry.layout(band: 103..<106, focus: 104..<105)
            guard paint.dim.count == 2, let focus = paint.focus, abs(focus.maxY - (height - 4 * cell)) < 0.001 else {
                return "the dim and focus layout is \(paint)"
            }
            // A band that starts above the screen or ends below it, or misses
            // it entirely, must not trap and must dim only what is on screen.
            let tall = geometry.layout(band: 50..<103, focus: 99..<100)
            guard tall.dim.count == 1, tall.focus == nil else { return "a band from above the screen painted \(tall)" }
            let below = geometry.layout(band: 2000..<2010, focus: 2005..<2006)
            guard below.dim.count == 1, abs(below.dim[0].height - CGFloat(geometry.visibleRows) * cell) < 0.001 else {
                return "a band below the screen did not dim the whole screen: \(below)"
            }
            let covered = paint.dim.reduce(0) { $0 + $1.height } + 3 * cell
            guard abs(covered - CGFloat(geometry.visibleRows) * cell) < 0.001 else {
                return "dimmed plus bright rows cover \(covered)pt of \(CGFloat(geometry.visibleRows) * cell)"
            }
        }
        let band = TerminalEvidenceAnchors.band(command: 50..<70, focus: 60..<61, context: 5)
        guard band == 55..<66 else { return "a 5-line band around row 60 is \(band)" }
        guard TerminalEvidenceAnchors.band(command: 50..<70, focus: 60..<61, context: 50) == 50..<70 else {
            return "a 50-line band was not clipped to the command's own rows"
        }
        return nil
    }

    private static func test_theExcerptKeepsTheChosenContext() -> String? {
        guard SRELeadEvidence.excerptRange(lineCount: 100, focus: (50, 1), context: 5) == 45..<56,
              SRELeadEvidence.excerptRange(lineCount: 100, focus: (2, 2), context: 5) == 0..<9,
              SRELeadEvidence.excerptRange(lineCount: 100, focus: (98, 1), context: 15) == 83..<100,
              SRELeadEvidence.excerptRange(lineCount: 100, focus: nil, context: 5) == 0..<11,
              SRELeadEvidence.excerptRange(lineCount: 0, focus: nil, context: 5) == 0..<0 else {
            return "the excerpt ranges are wrong"
        }
        guard SRELeadEvidenceContext.allCases.map(\.rawValue) == [5, 15, 50] else { return "the context choices moved" }
        return nil
    }

    private static func test_thePersonasEvidenceExampleParsesAndCites() -> String? {
        let fence = "```" + SRELeadEvidence.blockLanguage
        guard let start = SRELead.persona.range(of: fence) else { return "the persona has no sre-evidence example" }
        guard let close = SRELead.persona.range(of: "```", range: start.upperBound..<SRELead.persona.endIndex) else {
            return "the persona's example fence is never closed"
        }
        let blocks = SRELeadMarkdown.parse(String(SRELead.persona[start.lowerBound..<close.upperBound]))
        guard blocks.count == 1, case .codeBlock(let code, let language) = blocks[0],
              language == SRELeadEvidence.blockLanguage else { return "the example did not parse as one evidence block" }
        let claims = SRELeadEvidence.claims(in: code)
        guard claims.count == 2, claims.allSatisfy({ !$0.citations.isEmpty && !$0.text.isEmpty }) else {
            return "the persona's example teaches \(claims)"
        }
        guard SRELead.persona.contains("cite_as"), SRELeadEvidence.minimumQuoteLength <= claims[1].citations[0].quote.count
        else { return "the persona does not name cite_as, or its example quote is too short to check" }
        return nil
    }
}

// MARK: - Phase 4: the incident card's model

extension SRELeadMarkdownSelfTest {

    static let incidentCases: [(String, () -> String?)] = [
        ("aVerdictBlockParsesEveryField", test_aVerdictBlockParsesEveryField),
        ("aVerdictNeedsAStateAndIgnoresWhatItDoesNotKnow", test_aVerdictNeedsAStateAndIgnoresWhatItDoesNotKnow),
        ("anUnknownSeverityIsNeverHealthy", test_anUnknownSeverityIsNeverHealthy),
        ("followUpsAreCleanedDedupedAndCapped", test_followUpsAreCleanedDedupedAndCapped),
        ("theCardFindsItsBlocksAnywhereInTheAnswer", test_theCardFindsItsBlocksAnywhereInTheAnswer),
        ("theTimelineSummaryNeverSumsAnUnknownTime", test_theTimelineSummaryNeverSumsAnUnknownTime),
        ("timelineEntriesAndCaptions", test_timelineEntriesAndCaptions),
        ("aListFoldsPastFourItems", test_aListFoldsPastFourItems),
        ("theStoreKeepsWhenACommandRanAndForHowLong", test_theStoreKeepsWhenACommandRanAndForHowLong),
        ("thePersonasVerdictAndFollowUpExamplesParse", test_thePersonasVerdictAndFollowUpExamplesParse),
    ]

    private static let verdictBlock = """
    state: Crash loop
    severity: critical
    subject: payments-api · payments
    since: 21:14
    confidence: high
    """

    private static func test_aVerdictBlockParsesEveryField() -> String? {
        guard let verdict = SRELeadVerdict.parse(verdictBlock) else { return "a full verdict did not parse" }
        let want = SRELeadVerdict(state: "Crash loop", severity: .critical, subject: "payments-api · payments",
                                  since: "21:14", confidence: .high)
        guard verdict == want else { return "parsed \(verdict), want \(want)" }
        guard verdict.chips == ["payments-api · payments", "since 21:14"] else { return "chips are \(verdict.chips)" }
        guard verdict.severity.tint == .critical, verdict.confidence?.tint == .good,
              verdict.confidence?.title == "High confidence" else { return "the line's colours or words moved" }
        return nil
    }

    private static func test_aVerdictNeedsAStateAndIgnoresWhatItDoesNotKnow() -> String? {
        guard SRELeadVerdict.parse("severity: critical\nconfidence: high") == nil else {
            return "a verdict with no state parsed"
        }
        guard SRELeadVerdict.parse("state:   \nseverity: critical") == nil else { return "an empty state parsed" }
        let long = String(repeating: "x", count: 80)
        let text = "owner: payments team\nState: \"Image pull failure\"\nstate: second\nsubject: \(long)\nno colon here"
        guard let verdict = SRELeadVerdict.parse(text) else { return "a verdict with extra keys did not parse" }
        guard verdict.state == "Image pull failure", verdict.subject?.count == SRELeadVerdict.fieldLimit,
              verdict.since == nil, verdict.confidence == nil, verdict.chips.count == 1 else {
            return "parsed \(verdict)"
        }
        return nil
    }

    private static func test_anUnknownSeverityIsNeverHealthy() -> String? {
        for text in ["", "purple", "unknown", "maybe"] {
            guard SRELeadVerdict.Severity.parse(text) == .unknown else { return "\"\(text)\" is not unknown" }
        }
        guard SRELeadVerdict.Severity.unknown.tint == .neutral, SRELeadVerdict.Severity.parse("OK") == .healthy,
              SRELeadVerdict.Severity.parse("Degraded") == .warning, SRELeadVerdict.Severity.parse("SEV1") == .critical
        else { return "the severity words map wrongly" }
        guard SRELeadVerdict.Confidence.parse("Medium") == .medium, SRELeadVerdict.Confidence.parse("very") == nil,
              SRELeadVerdict.Confidence.low.tint == .warn else { return "the confidence words map wrongly" }
        return nil
    }

    private static func test_followUpsAreCleanedDedupedAndCapped() -> String? {
        let long = "Why " + String(repeating: "really ", count: 30) + "?"
        let text = """
        - Why did 2.14.0 move to pg-driver 9?
        2. "Is the database requiring TLS?"
        * Why did 2.14.0 move to pg-driver 9?

        \(long)
        Which nodes run payments-api?
        What changed in the config map?
        """
        let questions = SRELeadFollowUps.parse(text)
        let want = ["Why did 2.14.0 move to pg-driver 9?", "Is the database requiring TLS?",
                    "Which nodes run payments-api?"]
        guard questions == want else { return "parsed \(questions), want \(want)" }
        guard SRELeadFollowUps.parse("\n  \n").isEmpty else { return "blank lines made questions" }
        return nil
    }

    private static func test_theCardFindsItsBlocksAnywhereInTheAnswer() -> String? {
        let reply = """
        **Finding:** payments-api crash-loops.

        ```sre-followups
        Is the database requiring TLS?
        ```

        ```sre-verdict
        \(verdictBlock)
        ```

        ```sre-verdict
        state: A second verdict
        ```
        """
        let blocks = SRELeadMarkdown.parse(reply)
        let extras = SRELeadIncidentCard.extras(in: blocks)
        guard extras.verdict?.state == "Crash loop" else { return "the card read the verdict \(String(describing: extras.verdict))" }
        guard extras.followUps == ["Is the database requiring TLS?"] else { return "follow-ups are \(extras.followUps)" }
        let relocated = blocks.filter(SRELeadIncidentCard.isRelocated)
        guard relocated.count == 3, !SRELeadIncidentCard.isRelocated(blocks[0]),
              !SRELeadIncidentCard.isRelocated(.codeBlock("ls", language: "sh")) else {
            return "\(relocated.count) blocks are moved out of place"
        }
        guard SRELeadCommands.plan(for: blocks).commands.isEmpty else {
            return "a verdict or a follow-up was read as a command"
        }
        let plain = SRELeadIncidentCard.extras(in: SRELeadMarkdown.parse("Just text."))
        guard plain.verdict == nil, plain.followUps.isEmpty else { return "plain text grew a verdict" }
        return nil
    }

    private static func record(_ number: Int, duration: TimeInterval?, started: Date? = nil) -> SRELeadEvidenceRecord {
        SRELeadEvidenceRecord(number: number, command: "kubectl get pods", lines: ["a"], truncated: false,
                              startMarker: "S\(number)", endMarker: "E\(number)", startedAt: started, duration: duration)
    }

    private static func test_theTimelineSummaryNeverSumsAnUnknownTime() -> String? {
        let known = [SRELeadTimelineEntry(number: 1, record: record(1, duration: 0.9)),
                     SRELeadTimelineEntry(number: 2, record: record(2, duration: 0.64))]
        guard SRELeadTimeline.summary(known) == "2 commands \u{00B7} 1.5s" else {
            return "two known runs read \(SRELeadTimeline.summary(known))"
        }
        let partly = known + [SRELeadTimelineEntry(number: 3, record: nil)]
        guard SRELeadTimeline.summary(partly) == "3 commands" else {
            return "a dropped command was summed as zero: \(SRELeadTimeline.summary(partly))"
        }
        let untimed = [SRELeadTimelineEntry(number: 1, record: record(1, duration: nil))]
        guard SRELeadTimeline.summary(untimed) == "1 command", SRELeadTimeline.summary([]) == "0 commands" else {
            return "an untimed run reads \(SRELeadTimeline.summary(untimed))"
        }
        let formats = [0.94, 9.96, 14.4, 59.4, 125, -3].map(SRELeadTimeline.seconds)
        guard formats == ["0.9s", "10.0s", "14s", "59s", "2m 05s", "0.0s"] else { return "durations read \(formats)" }
        return nil
    }

    private static func test_timelineEntriesAndCaptions() -> String? {
        let store = SRELeadEvidenceStore()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let started = calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 21, minute: 38,
                                                         second: 2))
        store.record(command: "kubectl get pods -n payments", output: "a\nb", startMarker: "S1", endMarker: "E1",
                     startedAt: started, duration: 0.94)
        store.record(command: "kubectl describe pod x", output: "c", startMarker: "S2", endMarker: "E2")
        let entries = SRELeadTimeline.entries(for: [2, 1, 7], in: store)
        guard entries.map(\.number) == [1, 2, 7], entries[0].command == "kubectl get pods -n payments",
              entries[2].record == nil else { return "entries are \(entries)" }
        let formatter = SRELeadTimelineRow.timeFormatter
        let captions = entries.map { SRELeadTimeline.caption($0, formatter: formatter) }
        guard captions == ["21:38:02 \u{00B7} 0.9s", "Ran", "No longer kept"] else { return "captions are \(captions)" }
        let long = (1...(SRELeadEvidenceStore.lineCap + 5)).map { "row \($0)" }.joined(separator: "\n")
        store.record(command: "kubectl logs x", output: long, startMarker: "S3", endMarker: "E3", duration: 2)
        let cut = SRELeadTimeline.caption(SRELeadTimeline.entries(for: [3], in: store)[0], formatter: formatter)
        guard cut == "2.0s \u{00B7} output cut to the first \(SRELeadEvidenceStore.lineCap) lines" else {
            return "a cut output reads \(cut)"
        }
        guard SRELeadTimeline.entries(for: [1], in: nil).first?.record == nil else { return "no store still found a record" }
        return nil
    }

    private static func test_aListFoldsPastFourItems() -> String? {
        let folds = [0, 1, 4, 5, 9].map { SRELeadIncidentCard.collapsed(total: $0) }
        guard folds.map(\.visible) == [0, 1, 4, 4, 4], folds.map(\.hidden) == [0, 0, 0, 1, 5] else {
            return "folds are \(folds)"
        }
        let titles = [SRELeadIncidentCard.toggleTitle(hidden: 1, noun: "claim", expanded: false),
                      SRELeadIncidentCard.toggleTitle(hidden: 2, noun: "step", expanded: false),
                      SRELeadIncidentCard.toggleTitle(hidden: 2, noun: "step", expanded: true)]
        guard titles == ["Show 1 more claim", "Show 2 more steps", "Show fewer"] else { return "titles are \(titles)" }
        return nil
    }

    private static func test_theStoreKeepsWhenACommandRanAndForHowLong() -> String? {
        let store = SRELeadEvidenceStore()
        guard store.nextNumber == 1 else { return "a new store starts at \(store.nextNumber)" }
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        store.record(command: "a", output: "x", startMarker: "S", endMarker: "E", startedAt: at, duration: 1.5)
        store.record(command: "b", output: "y", startMarker: "S2", endMarker: "E2", duration: -2)
        guard store.nextNumber == 3, case .kept(let first) = store.lookup(1), first.startedAt == at,
              first.duration == 1.5, case .kept(let second) = store.lookup(2), second.duration == 0,
              second.startedAt == nil else { return "the store kept \(store.records)" }
        let done = SRELeadBridge.CompletedCommand(command: "a", output: "", startMarker: "S", endMarker: "E",
                                                  startedAt: at, finishedAt: at.addingTimeInterval(1.25))
        guard done.duration == 1.25 else { return "the bridge's duration is \(String(describing: done.duration))" }
        let untimed = SRELeadBridge.CompletedCommand(command: "a", output: "", startMarker: "S", endMarker: "E")
        guard untimed.duration == nil else { return "an untimed command has a duration" }
        return nil
    }

    private static func personaExample(_ language: String) -> String? {
        let fence = "```" + language
        guard let start = SRELead.persona.range(of: fence),
              let close = SRELead.persona.range(of: "```", range: start.upperBound..<SRELead.persona.endIndex) else {
            return nil
        }
        return String(SRELead.persona[start.lowerBound..<close.upperBound])
    }

    private static func test_thePersonasVerdictAndFollowUpExamplesParse() -> String? {
        guard let verdictExample = personaExample(SRELeadIncidentCard.verdictLanguage),
              let followExample = personaExample(SRELeadIncidentCard.followUpsLanguage) else {
            return "the persona is missing the sre-verdict or the sre-followups example"
        }
        let extras = SRELeadIncidentCard.extras(in: SRELeadMarkdown.parse(verdictExample + "\n\n" + followExample))
        guard let verdict = extras.verdict, verdict.severity != .unknown, verdict.confidence != nil,
              verdict.chips.count == 2 else { return "the persona's verdict example teaches \(String(describing: extras.verdict))" }
        guard extras.followUps.count == 2 else { return "the persona's follow-up example teaches \(extras.followUps)" }
        return nil
    }
}

#endif
