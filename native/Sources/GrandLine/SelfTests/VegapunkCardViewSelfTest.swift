// Grand Line - native macOS app.
//
// Vegapunk, Phase 1: the page's cards in a real window
// (`FM_RUN_VEGAPUNK_VIEW_TESTS`), the one window-backed Vegapunk suite. The
// model, the writes and the drafts store have headless suites of their own
// (`VegapunkCardSelfTest`, `VegapunkActionsSelfTest`,
// `VegapunkStoreSelfTest`). This one needs a window because keys,
// focus and a real click are properties of a window.
//
// The page reads the real-shaped fixture through a held runner, and writes
// through a second one that records each run and never runs a script. No
// case reaches a firstmate home but a scratch one.
//
// What it pins:
//
//  1. **The card**, as drawn: the stamp and themed line, the task and author,
//     the headline, the body, the reply and the day, the buttons with their
//     keys, the exact commands, and the read-only facts under it. With the
//     setting off, a notice says so and opens Settings, and the write
//     buttons are off.
//  2. **Keys belong to the focused card**, through real key events: with
//     focus elsewhere the window does not claim ⌘1 and the Go menu's own ⌘1
//     takes it, as AppKit offers a key equivalent to the key window's views
//     before the main menu. A real click on the card gives it the keys. Only
//     ⌘ plus 1 to 4 exactly, and only keys the card has. R goes to the reply
//     field without typing an r.
//  3. **Answering in words (GL-14)**: a press with nothing to send points at
//     what is missing, the words go in the file, the script's refusal is
//     shown as printed and the card stays, a timeout is unknown and reads
//     the fleet again, and only a success says sent, clears the draft and
//     reads the fleet again.
//  4. **Answering a pick**: the question, its options, the count line, an
//     open question pointed at, the picked option's words sent, and
//     "Something else" asking for words.
//  5. **Put aside**: a held work item releases, the day picked is the day
//     sent, and a day that is not after today is refused before anything
//     runs.
//  6. **The lock refuses** a key and a click alike, with nothing run.
//  7. **An attention and a note**: reading the state again, opening Crew,
//     and Got it closing the card for good.
//  8. **A draft survives a relaunch**, and is never laid over a different
//     question.
//  9. **The sea's window half** (Phase 2), in this suite's own window:
//     `VegapunkSceneWindowChecks` has the list.
// 10. **The line (Phase 3)**: the message box at the foot of the page, its
//     column capped and centred at 1x and 2x, its rounds scrolling rather
//     than growing the window, and the field growing with its words; I from
//     the card, Return sending through the recording runner with the words
//     on stdin, Escape back to the card; a failure keeping the words and the
//     request id, Wake again sending the same note, the lock refusing; a
//     card's thread opened by Return, beside the card or under it by the
//     column's width, sending a thread note; and the microphone recording
//     into the box through a fake engine.
// 11. **The merge card (Phase 4)**: "Not declared" painted, with no needle,
//     no dot and no tinted pixel, against a declared statement that paints
//     all three; the Merge button off until the checks read green, and the
//     strip saying why; no key merging it - ⌘1 to ⌘4, Return and Space -
//     and the button never taking the focus; one click running
//     `fm-pr-merge.sh` once with the task id, settling the card, logging the
//     merge and reading the pull request and the fleet again; the script's
//     refusal shown as printed; the lock refusing; the card's layout at 1x
//     and 2x, the strip directly over the buttons, nothing wider than the
//     card and the window never growing; and the instruments' notes on rest,
//     on a real click, and closed by Escape.
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

enum VegapunkCardViewSelfTest {

    static func run() -> Bool {
        NSApplication.shared.setActivationPolicy(.accessory)
        let wasLocked = AppLockGate.shared.isLocked
        let wasOn = AppSettings.shared.vegapunkAnswersCalls
        defer {
            AppLockGate.shared.setLocked(wasLocked)
            AppSettings.shared.vegapunkAnswersCalls = wasOn
        }
        var ok = true
        for each in [checkTheCard, checkTheFooterAtTheRunnersScale, checkKeysBelongToTheFocusedCard,
                     checkAnsweringInWords, checkAnsweringAPick, checkPutAside, checkTheLockRefuses,
                     checkAnAttentionAndANote, checkADraftSurvivesARelaunch, checkTheSea,
                     checkTheBoxAndItsKeys, checkANoteThatFails, checkTheThread, checkTheBoxLayout,
                     checkTheBoxRecords, checkTheMergeCardDrawn, checkNotDeclaredIsPainted,
                     checkMergeWaitsForGreen, checkNoKeyMerges, checkOneClickMergesOnce, checkAMergeThatIsRefused,
                     checkTheMergeCardLayout, checkTheInstrumentNotes] {
            AppLockGate.shared.setLocked(false)
            AppSettings.shared.vegapunkAnswersCalls = false
            var caseOK = true
            autoreleasepool { each(&caseOK) }
            ok = ok && caseOK
        }
        print(ok ? "VegapunkCardViewSelfTest: all checks passed" : "VegapunkCardViewSelfTest: FAILED")
        return ok
    }

    /// The sea's window half, which reads the sea's main-actor layers.
    private static func checkTheSea(_ ok: inout Bool) {
        let seaOK = MainActor.assumeIsolated { VegapunkSceneWindowChecks.run() }
        ok = ok && seaOK
    }

    /// Local noon on a fixed day (AGENTS.md, "Writing a self-test").
    static let today: Date = {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12)) ?? Date()
    }()

    private static func day(_ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 12)) ?? today
    }

    private static let palette = "grandline-palette-call"
    private static let reason = "Pick A or B for the palette. A keeps the blue hour, B goes warm."
    private static let refusal = "fm-captain-hold: task grandline-palette-call stays held: the away-posture record exists"

    /// The fixture with the call's reason in lettered options.
    private static func optionsJSON(prompt: String = "Which palette for the lock screen?") -> String {
        VegapunkSnapshotSelfTest.fullJSON.replacingOccurrences(
            of: reason, with: "\(prompt) (a) keep the blue hour (recommended) (b) go warm")
    }

    // MARK: The harness

    /// The page in an off-screen window, reading `json`, writing through a
    /// recording runner, and keeping drafts in `draftsFolder`.
    final class Harness {
        let home: URL
        let answers: URL
        let draftsFolder: URL
        let snapshots: VegapunkSnapshotSelfTest.HeldRunner
        let writes: VegapunkSnapshotSelfTest.HeldRunner
        /// The inbox's receipts, answered at once with `receipts`.
        let lines: VegapunkSnapshotSelfTest.HeldRunner
        /// The box's dictation engine.
        let boxEngine: VegapunkLineSelfTest.FakeBoxEngine
        let source: VegapunkSnapshotSource
        let page: VegapunkController
        let window: NSWindow
        var crewOpened = 0
        var settingsOpened = 0
        private let ownsDrafts: Bool

        /// `backingScale` lays the window out at that scale, not the screen's
        /// (`OffScreenProbeWindow.swift`, "runner's scale").
        init(json: String, draftsFolder: URL? = nil, backingScale: CGFloat? = nil,
             receipts: String = VegapunkCardViewSelfTest.quietReceipts) {
            let home = VegapunkSnapshotSelfTest.makeHome(script: VegapunkSnapshotSelfTest.successScript)
            // A write starts only where the script is. The recording runners
            // never run either script.
            for path in [VegapunkActions.holdScriptPath, VegapunkInboxLine.scriptPath,
                         "bin/\(VegapunkActions.mergeScriptName)"] {
                try? Data("#!/bin/bash\nexit 99\n".utf8).write(to: home.appendingPathComponent(path))
            }
            let temp = URL(fileURLWithPath: NSTemporaryDirectory())
            let answers = temp.appendingPathComponent("fm-vegapunk-view-answers-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: answers, withIntermediateDirectories: true)
            let drafts = draftsFolder
                ?? temp.appendingPathComponent("fm-vegapunk-view-drafts-\(UUID().uuidString)", isDirectory: true)
            let snapshots = VegapunkSnapshotSelfTest.HeldRunner()
            let writes = VegapunkSnapshotSelfTest.HeldRunner()
            let lines = VegapunkSnapshotSelfTest.HeldRunner(answer: VegapunkSnapshotSelfTest.exited(receipts))
            self.lines = lines
            self.home = home
            self.answers = answers
            self.draftsFolder = drafts
            self.ownsDrafts = draftsFolder == nil
            self.snapshots = snapshots
            self.writes = writes
            source = VegapunkSnapshotSource(home: { home }, runner: snapshots.run, timing: VegapunkSnapshotSelfTest.quick)
            let day = VegapunkCardViewSelfTest.today
            // `gh` at a path that is never run: the pull request read goes to
            // the recording runner like every write.
            let actions = VegapunkActions(home: { home }, runner: writes.run, temporaryDirectory: answers,
                                          today: { day }, ghPath: { VegapunkCardViewSelfTest.fakeGh })
            let line = VegapunkInboxLine(home: { home }, runner: lines.run, timing: VegapunkLineSelfTest.quick,
                                         desk: VegapunkDeskStore(directory: drafts))
            let engine = VegapunkLineSelfTest.FakeBoxEngine()
            boxEngine = engine
            let dictation = VegapunkLineDictation(engine: { engine })
            page = VegapunkController(source: source, actions: actions,
                                      drafts: VegapunkDraftStore(directory: drafts), line: line,
                                      dictation: dictation)
            window = OffScreenProbe.window(width: 1280, height: 1100, backingScale: backingScale)
            window.contentViewController = page
            page.debugCard.today = { day }
            page.onOpenCrew = { [unowned self] in self.crewOpened += 1 }
            page.onOpenSettings = { [unowned self] in self.settingsOpened += 1 }
            page.viewWillAppear()
            page.debugRefreshButton.performClick(nil)
            snapshots.complete(0, with: VegapunkSnapshotSelfTest.exited(json))
            VegapunkSnapshotSelfTest.spin { self.page.debugDesk.status == .shown }
            settle()
        }

        var card: VegapunkCardView { page.debugCard }
        var box: VegapunkLineView { page.debugLineView }
        var thread: VegapunkThreadView { page.debugThreadView }

        /// A real key-down, sent to the window's first responder.
        func key(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = []) {
            window.sendEvent(VegapunkCardViewSelfTest.keyEvent(code, characters, in: window, modifiers: modifiers))
            settle()
        }

        /// Words typed into the message box, as the keyboard puts them in.
        func typeInBox(_ text: String) {
            window.makeFirstResponder(box.textView)
            box.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }

        /// The note runs so far: the request id and the words on stdin.
        var notes: [(requestID: String, body: String)] {
            writes.invocations.compactMap { invocation in
                let arguments = Array(invocation.arguments.dropFirst())
                guard arguments.count == 5, arguments[0] == "note" else { return nil }
                return (arguments[2], invocation.stdin.map { String(decoding: $0, as: UTF8.self) } ?? "")
            }
        }

        func settle() {
            page.view.layoutSubtreeIfNeeded()
        }

        /// The keys, as a real key-down: the window offers it to its views.
        @discardableResult
        func command(_ digit: Int, _ extra: NSEvent.ModifierFlags = []) -> Bool {
            window.performKeyEquivalent(with: key(digit, extra))
        }

        func key(_ digit: Int, _ extra: NSEvent.ModifierFlags = []) -> NSEvent {
            let codes: [Int: UInt16] = [1: 18, 2: 19, 3: 20, 4: 21, 5: 23]
            return VegapunkCardViewSelfTest.keyEvent(codes[digit] ?? 18, "\(digit)", in: window,
                                                     modifiers: NSEvent.ModifierFlags.command.union(extra))
        }

        /// Turns the run loop until the page has had time to settle a write.
        func turn() { VegapunkSnapshotSelfTest.spin(for: 0.05) }

        /// The keyboard's way to a row: focus its press surface and send a
        /// real Return. (A row presses through a click recognizer, which a
        /// direct `mouseDown` never reaches.)
        func press(row id: String) -> Bool {
            guard let row = page.debugQueue.debugRow(id),
                  let surface = VegapunkCardViewSelfTest.firstSubview(of: HoverHighlightView.self, in: row),
                  window.makeFirstResponder(surface) else { return false }
            window.sendEvent(VegapunkCardViewSelfTest.keyEvent(36, "\r", in: window))
            settle()
            return page.debugSelectedID == id
        }

        func type(_ text: String) {
            let textView = card.replyField.textView
            window.makeFirstResponder(textView)
            textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }

        func close() {
            page.viewWillDisappear()
            page.viewDidDisappear()
            window.close()
            VegapunkSnapshotSelfTest.remove(home)
            VegapunkSnapshotSelfTest.remove(answers)
            if ownsDrafts { VegapunkSnapshotSelfTest.remove(draftsFolder) }
        }
    }

    static func keyEvent(_ code: UInt16, _ characters: String, in window: NSWindow,
                         modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                         timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: window.windowNumber, context: nil,
                         characters: characters, charactersIgnoringModifiers: characters,
                         isARepeat: false, keyCode: code)!
    }

    static func firstSubview<T: NSView>(of type: T.Type, in view: NSView) -> T? {
        for subview in view.subviews {
            if let match = subview as? T { return match }
            if let match = firstSubview(of: type, in: subview) { return match }
        }
        return nil
    }

    private static func lines(_ card: VegapunkCardView) -> [String] {
        card.commandBox.debugLines.map { "\($0.key) \($0.command)" }
    }

    // MARK: 1 - the card

    private static func checkTheCard(_ ok: inout Bool) {
        print("\n-- the card, as drawn --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card
        check(harness.page.debugSelectedID == "hold:\(palette)" && !card.isHidden,
              "the page opens on the first call's card", &ok)
        check(card.debugStamp == "Decision" && card.debugThemedLine == "Captain\u{2019}s call"
                && card.debugStampDetail == "\(palette) \u{00B7} firstmate",
              "the stamp, its line, the task and who wrote it: \(card.debugStamp), \(card.debugStampDetail)", &ok)
        check(card.debugHeadline == "Pick the palette for the lock screen" && card.debugBody == reason
                && card.debugYouAsked.isEmpty,
              "the headline and the reason, and no You asked without a brief", &ok)
        check(card.debugReplyShown && card.debugPutAsideShown && card.debugReplyCaption == "Your answer, in words",
              "a reply field and a day to put it aside until", &ok)
        check(card.debugButtonTitles == ["Put aside", "Send the answer"] && card.debugKeys == ["\u{2318}2", "\u{2318}1"],
              "the buttons and their keys: \(card.debugButtonTitles) \(card.debugKeys)", &ok)
        checkTheFooter(card, "with room", &ok)
        checkTheFooterWrapsAtTheFloor(harness, "at the floor", countLine: false, &ok)
        check(lines(card) == ["\u{2318}1 fm-captain-hold.sh answer \(palette) --decision-file <your answer>",
                              "\u{2318}2 fm-captain-hold.sh hold \(palette) --reason \(VegapunkActions.reasonPlaceholder) "
                                  + "--until 2026-12-18"],
              "the exact commands, before the click: \(lines(card))", &ok)
        check(card.commandBox.debugCaption == "Write your answer first." && card.commandBox.debugPreview.isEmpty,
              "nothing is said to be sent before there are words: \(card.commandBox.debugCaption)", &ok)
        check(harness.page.debugDetail.debugHeaderTitle == "Details"
                && harness.page.debugDetail.debugFacts.contains("Hold kind\tcaptain"),
              "the row's facts are under the card", &ok)

        check(harness.page.debugAnsweringNoticeShown && card.debugButtonsEnabled == [false, false]
                && card.debugHints.map(\.alphaValue) == [0.5, 0.5],
              "with the setting off, a notice says so and the write buttons and their keys are dimmed: "
                + "\(card.debugButtonsEnabled)", &ok)
        harness.page.debugOpenSettingsButton.performClick(nil)
        check(harness.settingsOpened == 1, "the notice opens Settings", &ok)
        AppSettings.shared.vegapunkAnswersCalls = true
        check(!harness.page.debugAnsweringNoticeShown && card.debugButtonsEnabled == [true, true]
                && card.debugHints.map(\.alphaValue) == [1, 1],
              "turning it on hides the notice and wakes the buttons at once", &ok)
    }

    /// What each part of the footer needs, measured on fresh parts that no
    /// footer has placed: the count line, and each key and button.
    private static func oneRowWidth(_ card: VegapunkCardView) -> CGFloat {
        let count = NSTextField(labelWithString: card.debugCount)
        count.font = HelmType.caption()
        var width = card.debugCount.isEmpty ? 0 : count.fittingSize.width + HelmMetrics.s3
        for (index, (key, title)) in zip(card.debugKeys, card.debugButtonTitles).enumerated() {
            let button = HelmButton(title: title, variant: index == card.debugButtonTitles.count - 1 ? .primary : .secondary)
            let hint = HelmKeyHint(keys: [HelmKeyHint.command, String(key.dropFirst())])
            width += (key.isEmpty ? 0 : hint.fittingSize.width + HelmMetrics.s1) + button.fittingSize.width
            if index > 0 { width += HelmMetrics.s3 }
        }
        return width
    }

    /// Every part of the footer sits inside it at the width it needs, and no
    /// two overlap: what a footer must hold at any width. Each key is just
    /// before its button: `s1` away on a row, and in its column's slot when
    /// the buttons stack.
    private static func checkThePartsFit(_ card: VegapunkCardView, _ what: String, stacked: Bool = false,
                                         _ ok: inout Bool) {
        let footer = card.debugFooter
        // Where a stack would align each part: a label's frame is 2pt wider
        // each side than its words.
        func aligned(_ view: NSView) -> NSRect { view.alignmentRect(forFrame: view.frame) }
        var parts: [(String, NSRect)] = []
        if !footer.countLabel.isHidden {
            parts.append(("the count line", aligned(footer.countLabel)))
            check(abs(aligned(footer.countLabel).minX) < 0.5,
                  "\(what): the count line's words start on the column's edge: \(aligned(footer.countLabel).minX)", &ok)
            let fresh = NSTextField(labelWithString: card.debugCount)
            fresh.font = HelmType.caption()
            check(footer.countLabel.frame.width >= fresh.fittingSize.width - 0.5,
                  "\(what): the count line has the width its words need: \(footer.countLabel.frame.width) "
                    + "for \(fresh.fittingSize.width)", &ok)
        }
        for (hint, button) in zip(card.debugHints, card.buttons) {
            let fresh = HelmKeyHint(keys: hint.debugCapGlyphs).fittingSize.width
            if !hint.isHidden {
                parts.append(("\(button.title)'s key", aligned(hint)))
                let gap = aligned(button).minX - aligned(hint).maxX
                let slot = stacked ? (card.debugHints.map(\.frame.width).max() ?? 0) - hint.frame.width : 0
                check(abs(hint.frame.width - fresh) <= 1 && abs(gap - HelmMetrics.s1 - slot) <= 1,
                      "\(what): \(button.title)'s key sits \(HelmMetrics.s1)pt past its slot before it, at its own "
                        + "width: gap \(gap), width \(hint.frame.width) for \(fresh)", &ok)
            }
            parts.append((button.title, aligned(button)))
            let needs = HelmButton(title: button.title).fittingSize.width
            check(button.frame.width >= needs - 1, "\(what): \(button.title) keeps its width: \(button.frame.width) for \(needs)", &ok)
        }
        let bounds = footer.bounds.insetBy(dx: -0.5, dy: -0.5)
        for (name, frame) in parts {
            check(bounds.contains(frame), "\(what): \(name) is inside the footer: \(frame) in \(footer.bounds)", &ok)
        }
        for (first, a) in parts.enumerated() {
            for b in parts.dropFirst(first + 1) where a.1.insetBy(dx: 0.5, dy: 0.5).intersects(b.1) {
                fail("\(what): \(a.0) overlaps \(b.0): \(a.1) and \(b.1)", &ok)
            }
        }
    }

    /// One device pixel of `view`'s window: 0.5pt on a dev Mac, 1pt on a
    /// GitHub runner.
    private static func onePixel(_ view: NSView) -> CGFloat { 1 / (view.window?.backingScaleFactor ?? 1) }

    /// With room to spare, the footer is one row: the count line at the
    /// leading edge, the buttons at the trailing edge, each key beside its
    /// button.
    ///
    /// "One row" is measured, not bucketed. Each part is centred on the row
    /// and then snapped to the pixel grid, so each centre may be up to half a
    /// pixel off and two may differ by a pixel. Rounding each centre to a
    /// whole point split one row into "rows [14, 15]" on a 1x runner and
    /// never on a 2x Mac: at 1x a key's centre snaps half a point above its
    /// button's (14.0 and 14.5), and 14.5 rounds up.
    private static func checkTheFooter(_ card: VegapunkCardView, _ what: String, _ ok: inout Bool) {
        card.layoutSubtreeIfNeeded()
        let footer = card.debugFooter
        let needs = oneRowWidth(card)
        guard card.debugHints.count == 2, footer.bounds.width > needs + 24 else {
            fail("\(what), fixture: the footer has no room to spare (\(footer.bounds.width) for \(needs)), so a "
                 + "row that packs its parts and one that spreads them look the same", &ok)
            return
        }
        checkThePartsFit(card, what, &ok)
        let pixel = onePixel(footer)
        func aligned(_ view: NSView) -> NSRect { view.alignmentRect(forFrame: view.frame) }
        let parts = ([footer.countLabel] + card.debugHints + card.buttons).filter { !$0.isHidden }
        let centres = parts.map { aligned($0).midY }
        check((centres.max() ?? 0) - (centres.min() ?? 0) <= pixel + 0.01,
              "\(what), one row: every part is centred within a pixel (\(pixel)pt) of the others: \(centres)", &ok)
        check(footer.countLabel.isHidden || abs(aligned(footer.countLabel).minX) <= pixel / 2 + 0.01,
              "\(what): the count line leads: \(aligned(footer.countLabel).minX)", &ok)
        let trailing = aligned(card.buttons.last ?? footer).maxX
        check(abs(trailing - footer.bounds.width) <= pixel / 2 + 0.01,
              "\(what): the default button ends at the trailing edge: \(trailing) in \(footer.bounds.width)", &ok)
    }

    /// At the page's floor the card is narrower than the footer's one row.
    /// The footer wraps rather than widening the card, so the window keeps
    /// its width: a count line takes a row of its own, then each button with
    /// its key at the trailing edge, the default last.
    private static func checkTheFooterWrapsAtTheFloor(_ harness: Harness, _ what: String, countLine: Bool,
                                                     _ ok: inout Bool) {
        let window = harness.window
        let card = harness.card
        let floor = ModuleTable.minimumContentWidth(for: .vegapunk)
        let height = window.contentView?.bounds.height ?? 1100
        window.setContentSize(NSSize(width: floor, height: height))
        window.contentView?.layoutSubtreeIfNeeded()
        defer {
            window.setContentSize(NSSize(width: 1280, height: height))
            window.contentView?.layoutSubtreeIfNeeded()
        }
        let footer = card.debugFooter
        let width = window.contentView?.bounds.width ?? 0
        check(abs(width - floor) < 0.5,
              "\(what): the card keeps the window at the page's \(Int(floor))pt floor: \(width)", &ok)
        let needs = oneRowWidth(card)
        guard footer.bounds.width > 0, footer.bounds.width < needs else {
            fail("\(what), fixture: the footer fits one row (\(footer.bounds.width) for \(needs)), so the wrap "
                 + "is never tried", &ok)
            return
        }
        checkThePartsFit(card, what, stacked: true, &ok)
        // Measured against a pixel, never rounded to a whole point: see
        // `checkTheFooter`.
        let pixel = onePixel(footer)
        let buttonsTop = card.buttons.map(\.frame.minY).min() ?? 0
        let ends = card.buttons.map { abs($0.frame.maxX - footer.bounds.width) <= pixel / 2 + 0.01 }
        if countLine {
            check(!footer.countLabel.isHidden && footer.countLabel.frame.maxY <= buttonsTop
                    && footer.countLabel.frame.minX < 0.5,
                  "\(what), the count line has a row of its own above the buttons: "
                    + "\(footer.countLabel.frame), buttons from \(buttonsTop)", &ok)
        } else {
            check(footer.countLabel.isHidden, "\(what), a card with nothing to count shows no count line", &ok)
        }
        check(ends == [true, true] && (card.buttons.last?.frame.minY ?? 0) > (card.buttons.first?.frame.maxY ?? 0),
              "\(what), each button ends at the trailing edge on its own row, the default last: \(ends)", &ok)
        let widths = card.buttons.map(\.frame.width)
        let keys = card.debugHints.map(\.frame.minX)
        check((widths.max() ?? 0) - (widths.min() ?? 0) <= pixel + 0.01
                && (keys.max() ?? 0) - (keys.min() ?? 0) <= pixel + 0.01,
              "\(what), the stacked buttons share one width and their keys one column: widths \(widths), "
                + "keys at \(keys)", &ok)
        check(footer.frame.height >= (card.buttons.last?.frame.maxY ?? 0) - 0.5,
              "\(what), the footer is as tall as its rows: \(footer.frame.height)", &ok)
    }

    /// The footer again, laid out at a GitHub runner's 1x scale. A dev Mac
    /// is 2x, and a part centred on a half point is exact there and rounds
    /// by a pixel on the runner: this case is what CI sees, on any Mac.
    private static func checkTheFooterAtTheRunnersScale(_ ok: inout Bool) {
        print("\n-- the footer at a runner's 1x scale --")
        for (json, countLine) in [(VegapunkSnapshotSelfTest.fullJSON, false), (optionsJSON(), true)] {
            let harness = Harness(json: json, backingScale: 1)
            defer { harness.close() }
            guard harness.window.backingScaleFactor == 1, !harness.card.isHidden else {
                fail("fixture: the window is not at 1x (\(harness.window.backingScaleFactor)), or shows no card", &ok)
                continue
            }
            let card = countLine ? "a count line" : "no count line"
            checkTheFooter(harness.card, "at 1x, with room and \(card)", &ok)
            checkTheFooterWrapsAtTheFloor(harness, "at 1x, at the floor with \(card)", countLine: countLine, &ok)
        }
    }

    // MARK: 2 - keys

    /// Stands in for the shell the Go menu targets, and records what it was
    /// asked to show.
    private final class GoRecorder: NSObject {
        private(set) var shown: [String] = []
        @objc func selectModuleFromMenu(_ sender: NSMenuItem) {
            shown.append(sender.representedObject as? String ?? "?")
        }
    }

    private static func checkKeysBelongToTheFocusedCard(_ ok: inout Bool) {
        print("\n-- keys belong to the focused card --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card
        let recorder = GoRecorder()
        let menu = AppDelegate().buildMenu(installing: false, targets: MenuTargets(shell: recorder, navigator: NSObject()))

        harness.window.makeFirstResponder(nil)
        check(!card.ownsFocus && !harness.command(1) && card.debugStatus.isEmpty,
              "focus elsewhere: the window does not claim \u{2318}1", &ok)
        check(menu.performKeyEquivalent(with: harness.key(1)) && recorder.shown == [WorkspaceModule.home.rawValue],
              "so the Go menu's own \u{2318}1 goes Home, as before: \(recorder.shown)", &ok)

        // A real click on the card's own ground, inside its padding. The sea
        // above it (Phase 2) can put the card below the window's fold, so it
        // is scrolled into view first, as the captain would.
        card.scrollToVisible(card.bounds)
        harness.settle()
        let ground = card.convert(NSPoint(x: card.bounds.minX + 6, y: card.bounds.midY), to: nil)
        let hit = ConnectionsCardsSelfTest.realClick(at: ground, in: harness.window)
        check(hit != nil && card.ownsFocus,
              "a click on the card gives it the keys (hit \(String(describing: hit.map { type(of: $0) })))", &ok)

        check(harness.command(1) && harness.writes.invocations.isEmpty
                && card.debugStatus == VegapunkActions.Refusal.answeringOff.message,
              "\u{2318}1 is the card's: with the setting off it says why, and runs nothing: \(card.debugStatus)", &ok)
        for extra: NSEvent.ModifierFlags in [.option, .shift, .control] {
            check(!harness.command(1, extra), "\u{2318}1 with \(extra) held is not a card key", &ok)
        }
        check(!harness.command(3) && !harness.command(4) && !harness.command(5),
              "keys the card has no button for are left alone", &ok)

        // R, as a real key-down, goes to the reply field and types nothing.
        harness.window.makeFirstResponder(card)
        harness.window.sendEvent(keyEvent(15, "r", in: harness.window))
        check(harness.window.firstResponder === card.replyField.textView && card.replyField.string.isEmpty,
              "R goes to the reply field without typing an r", &ok)
        let reply: [(NSEvent.ModifierFlags, Bool)] = [([], true), (.shift, true), (.command, false), (.option, false),
                                                      (.control, false)]
        for (modifiers, isReply) in reply {
            check(VegapunkCardView.isReplyKey(keyEvent(15, "r", in: harness.window, modifiers: modifiers)) == isReply,
                  "R with \(modifiers) is \(isReply ? "" : "not ")the reply key", &ok)
        }
    }

    // MARK: 3 - answering in words

    private static func checkAnsweringInWords(_ ok: inout Bool) {
        print("\n-- answering in words --")
        AppSettings.shared.vegapunkAnswersCalls = true
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card
        harness.window.makeFirstResponder(card)
        check(harness.command(1) && harness.writes.invocations.isEmpty && card.debugStatus == "Write your answer first."
                && harness.window.firstResponder === card.replyField.textView,
              "nothing to send: it says so and points at the reply field: \(card.debugStatus)", &ok)

        let words = "Keep the blue hour, and the lighthouse."
        harness.type(words)
        check(card.commandBox.debugPreview == words && card.commandBox.debugCaption.hasPrefix("<your answer> is a private file"),
              "the box shows the words the file will hold: \(card.commandBox.debugPreview)", &ok)

        // ⌘1 from inside the reply field: the field is inside the card.
        check(harness.command(1) && harness.writes.invocations.count == 1, "\u{2318}1 sends from the reply field", &ok)
        let invocation = harness.writes.invocations.first
        let file = invocation?.arguments.count == 5 ? invocation?.arguments[4] : nil
        check(invocation.map { Array($0.arguments.dropFirst()) } == ["answer", palette, "--decision-file", file ?? "-"],
              "the run is the box's first line, closing the call: \(invocation?.arguments.dropFirst() ?? [])", &ok)
        check(file.flatMap { FileManager.default.contents(atPath: $0) } == Data(words.utf8),
              "the file holds the words", &ok)
        check(card.debugStatus.hasPrefix("Sending your answer") && card.debugButtonsEnabled == [false, false],
              "it says it is sending, and nothing else can be pressed: \(card.debugStatus)", &ok)
        check(harness.command(1) && harness.writes.invocations.count == 1, "a second \u{2318}1 sends nothing more", &ok)

        // The script's own refusal: shown as printed, and the card stays.
        harness.writes.complete(0, with: VegapunkSnapshotSelfTest.exited("", stderr: refusal, status: 1))
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
        check(card.debugStatus == refusal && card.shown?.taskID == palette && card.replyField.string == words
                && card.debugButtonsEnabled == [true, true],
              "a refusal is shown as the script said it, and the card stays open: \(card.debugStatus)", &ok)
        check(harness.snapshots.invocations.count == 1 && file.map { !FileManager.default.fileExists(atPath: $0) } == true,
              "nothing is read again after a refusal, and its file is gone", &ok)

        // The draft is written on the page's own delay.
        let drafts = harness.draftsFolder
        let digest = card.shown?.questionDigest ?? ""
        VegapunkSnapshotSelfTest.spin(timeout: VegapunkController.draftSaveDelay + 3) {
            VegapunkDraftStore(directory: drafts).draft(for: "call:\(palette)", question: digest)?.reply == words
        }
        check(VegapunkDraftStore(directory: drafts).draft(for: "call:\(palette)", question: digest)?.reply == words,
              "the unsent words are kept as a draft", &ok)

        // A timeout: unknown, never sent, and the fleet is read again.
        harness.command(1)
        let timedOut = SubprocessResult(outcome: .timedOut, status: -1, stdoutData: Data(), stderrData: Data(),
                                        duration: VegapunkActions.writeTimeout)
        harness.writes.complete(1, with: timedOut)
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
        check(card.debugStatus.contains("not known whether firstmate recorded it") && card.replyField.string == words,
              "a timeout is unknown, not sent: \(card.debugStatus)", &ok)
        check(harness.snapshots.invocations.count == 2, "and the fleet is read again", &ok)
        harness.snapshots.complete(1, with: VegapunkSnapshotSelfTest.exited(VegapunkSnapshotSelfTest.fullJSON))
        VegapunkSnapshotSelfTest.spin { !harness.source.isReading }
        check(card.shown?.taskID == palette && card.replyField.string == words,
              "the same call read again keeps what was typed", &ok)

        // Only a success says sent, clears the draft and reads again.
        harness.command(1)
        harness.writes.complete(2, with: VegapunkSnapshotSelfTest.exited("answered: \(palette)"))
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
        check(card.debugStatus == "Sent. firstmate recorded your answer and closed \(palette).",
              "a success says what firstmate did: \(card.debugStatus)", &ok)
        check(VegapunkDraftStore(directory: drafts).file.drafts["call:\(palette)"] == nil
                && harness.snapshots.invocations.count == 3,
              "the draft is gone and the fleet is read again", &ok)
    }

    // MARK: 4 - answering a pick

    private static func checkAnsweringAPick(_ ok: inout Bool) {
        print("\n-- answering a pick --")
        AppSettings.shared.vegapunkAnswersCalls = true
        let harness = Harness(json: optionsJSON())
        defer { harness.close() }
        let card = harness.card
        guard let question = card.questionViews.first, card.questionViews.count == 1 else {
            fail("the lettered reason has no question: \(card.questionViews.count)", &ok)
            return
        }
        check(question.debugPrompt.isEmpty
                && question.cards.map(\.debugTitle) == ["A \u{00B7} Recommended", "B", "Something else"]
                && question.cards.map(\.debugBody).prefix(2) == ["keep the blue hour", "go warm"],
              "one question, its options in their own words, then Something else: "
                + "\(question.cards.map(\.debugTitle))", &ok)
        check(card.debugCount == "1 to answer" && card.debugReplyCaption == "Anything to add (optional)",
              "the count line, and the reply is optional", &ok)
        checkTheFooter(card, "with room and a count line", &ok)
        checkTheFooterWrapsAtTheFloor(harness, "at the floor", countLine: true, &ok)

        harness.window.makeFirstResponder(card)
        harness.command(1)
        check(card.debugStatus == "Pick an answer first."
                && harness.window.firstResponder === question.cards.first && harness.writes.invocations.isEmpty,
              "an open question is pointed at, not sent: \(card.debugStatus)", &ok)
        // R from a focused option: the option passes the key up to the card.
        harness.window.sendEvent(keyEvent(15, "r", in: harness.window))
        check(harness.window.firstResponder === card.replyField.textView && card.replyField.string.isEmpty,
              "R from an option goes to the reply field", &ok)

        question.cards[2].debugPress()
        check(harness.window.firstResponder === card.replyField.textView
                && card.debugReplyCaption == "Your answer, in words, for \u{201C}Something else\u{201D}",
              "Something else asks for words, and goes to the field: \(card.debugReplyCaption)", &ok)
        harness.command(1)
        check(card.debugStatus == "Write your answer first." && harness.writes.invocations.isEmpty,
              "and is not sent without them", &ok)

        question.cards[1].debugPress()
        let words = "Which palette for the lock screen? (b) go warm"
        check(card.debugCount == "1 of 1 picked \u{00B7} 1 changed" && card.commandBox.debugPreview == words
                && card.debugReplyCaption == "Anything to add (optional)",
              "B is picked, against the recommended A: \(card.debugCount), \(card.commandBox.debugPreview)", &ok)
        harness.window.makeFirstResponder(card)
        harness.command(1)
        let file = harness.writes.invocations.first.flatMap { $0.arguments.count == 5 ? $0.arguments[4] : nil }
        check(file.flatMap { FileManager.default.contents(atPath: $0) } == Data(words.utf8),
              "the file holds the option's words, never only its letter", &ok)
        harness.writes.complete(0, with: VegapunkSnapshotSelfTest.exited("answered: \(palette)"))
        VegapunkSnapshotSelfTest.spin { card.sending == nil }

        // Sent: settled until the fleet is read again.
        check(card.settled && card.debugButtonsEnabled == [false, false] && card.draft == nil,
              "a sent card is settled: no button sends, and it offers no draft", &ok)
        harness.command(1)
        card.buttons.last?.performClick(nil)
        harness.turn()
        check(harness.writes.invocations.count == 1 && card.debugStatus.hasPrefix("Sent."),
              "and a second \u{2318}1 or click sends nothing: \(card.debugStatus)", &ok)
        check(card.debugClosing.isEmpty && !card.replyField.textView.isEditable,
              "it reads back what was sent: no closing line, and the reply is not edited", &ok)
        let hit = ConnectionsCardsSelfTest.realClick(at: ConnectionsCardsSelfTest.centre(of: question.cards[0]),
                                                     in: harness.window)
        question.cards[0].debugPress()
        check(hit === card && card.debugCount == "1 of 1 picked \u{00B7} 1 changed"
                && !question.cards[0].isSelected && question.cards[1].isSelected,
              "and its options take no click or key: \(String(describing: hit)), \(card.debugCount)", &ok)
    }

    // MARK: 5 - put aside

    private static func checkPutAside(_ ok: inout Bool) {
        print("\n-- put aside --")
        AppSettings.shared.vegapunkAnswersCalls = true
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card
        let widget = "grandline-widget-call"
        check(harness.press(row: "queued:\(widget)") && card.shown?.taskID == widget && card.ownsFocus,
              "a row picked from the keyboard opens its card, which takes the keys", &ok)
        check(lines(card) == ["\u{2318}1 fm-captain-hold.sh answer \(widget) --decision-file <your answer> --release",
                              "\u{2318}2 fm-captain-hold.sh hold \(widget) --reason 'revisit once the Developer ID lands' "
                                  + "--until 2026-12-18"],
              "a held work item releases, and the day starts at tomorrow: \(lines(card))", &ok)

        card.putAsideDate.debugPick(today)
        harness.command(2)
        check(card.debugStatus == "Pick a day after today to put it aside until (not 2026-12-17)."
                && harness.writes.invocations.isEmpty,
              "today is refused before anything runs: \(card.debugStatus)", &ok)

        card.putAsideDate.debugPick(day(24))
        check(lines(card).last?.hasSuffix("--until 2026-12-24") == true, "the box follows the day picked", &ok)
        harness.window.makeFirstResponder(card)
        check(harness.command(2), "\u{2318}2 is Put aside", &ok)
        check(harness.writes.invocations.first.map { Array($0.arguments.dropFirst()) }
                == ["hold", widget, "--reason", "revisit once the Developer ID lands", "--until", "2026-12-24"]
                && (try? FileManager.default.contentsOfDirectory(atPath: harness.answers.path))?.isEmpty == true,
              "the run is the box's line, and writes no answer file", &ok)
        harness.writes.complete(0, with: VegapunkSnapshotSelfTest.exited(widget))
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
        check(card.debugStatus == "Put aside. firstmate holds \(widget) until 2026-12-24." && card.settled,
              "it says until when: \(card.debugStatus)", &ok)
    }

    // MARK: 6 - the lock

    private static func checkTheLockRefuses(_ ok: inout Bool) {
        print("\n-- a locked app refuses a key and a click alike --")
        AppSettings.shared.vegapunkAnswersCalls = true
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card
        harness.type("Keep the blue hour.")
        AppLockGate.shared.setLocked(true)
        check(harness.command(1) && card.debugStatus == VegapunkActions.Refusal.locked.message,
              "\u{2318}1 while locked: \(card.debugStatus)", &ok)
        card.setStatus(nil)
        card.buttons.last?.performClick(nil)
        check(card.debugStatus == VegapunkActions.Refusal.locked.message, "a click while locked", &ok)
        check(harness.writes.invocations.isEmpty, "nothing ran", &ok)
        AppLockGate.shared.setLocked(false)
        card.buttons.last?.performClick(nil)
        check(harness.writes.invocations.count == 1, "unlocked, the same click sends", &ok)
        harness.writes.complete(0, with: VegapunkSnapshotSelfTest.exited("answered: \(palette)"))
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
    }

    // MARK: 7 - an attention and a note

    private static func checkAnAttentionAndANote(_ ok: inout Bool) {
        print("\n-- an attention and a note --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card
        let lane = "grandline-unknown-lane"
        check(harness.press(row: "attention:\(lane)") && card.debugStamp == "Attention"
                && card.debugThemedLine == "Signal flag" && card.debugButtonTitles == ["Open in Crew", "Read it again"]
                && !card.debugReplyShown,
              "an attention: \(card.debugStamp), \(card.debugButtonTitles)", &ok)
        check(lines(card) == ["\u{2318}1 fm-crew-state.sh \(lane)"], "its one command is a read: \(lines(card))", &ok)
        check(harness.command(1) && harness.writes.invocations.first?.arguments.last == lane,
              "\u{2318}1 reads the state again, with the setting off", &ok)
        harness.writes.complete(0, with: VegapunkSnapshotSelfTest.exited("state: unknown \u{00B7} worktree gone"))
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
        check(card.debugStatus == "state: unknown \u{00B7} worktree gone", "and shows what it read", &ok)
        check(harness.command(2) && harness.crewOpened == 1, "\u{2318}2 opens Crew", &ok)

        check(harness.press(row: "landed:grandline-whiteboard-sync") && card.debugStamp == "Note"
                && card.debugThemedLine == "Ship\u{2019}s log" && card.debugButtonTitles == [VegapunkCardView.gotItTitle]
                && card.debugKeys == ["\u{2318}1"] && card.commandBox.debugCommandText.isEmpty,
              "a note: nothing to run, and Got it on \u{2318}1", &ok)
        check(harness.command(1) && card.isHidden && harness.page.debugSelectedID == nil,
              "Got it closes the card", &ok)
        harness.page.debugRefreshButton.performClick(nil)
        harness.snapshots.complete(1, with: VegapunkSnapshotSelfTest.exited(VegapunkSnapshotSelfTest.fullJSON))
        VegapunkSnapshotSelfTest.spin { !harness.source.isReading }
        check(card.isHidden && harness.page.debugSelectedID == nil, "and a refresh does not open one again", &ok)
    }

    // MARK: 8 - drafts

    private static func checkADraftSurvivesARelaunch(_ ok: inout Bool) {
        print("\n-- a draft survives a relaunch --")
        let drafts = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fm-vegapunk-view-relaunch-\(UUID().uuidString)", isDirectory: true)
        defer { VegapunkSnapshotSelfTest.remove(drafts) }
        let first = Harness(json: optionsJSON(), draftsFolder: drafts)
        first.card.questionViews.first?.cards[1].debugPress()
        first.type("and keep the lighthouse")
        // Closing the page writes it at once, without waiting for the delay.
        first.close()

        let second = Harness(json: optionsJSON(), draftsFolder: drafts)
        defer { second.close() }
        let picked = second.card.questionViews.first?.cards.map(\.isSelected)
        check(picked == [false, true, false] && second.card.replyField.string == "and keep the lighthouse"
                && second.card.debugCount == "1 of 1 picked \u{00B7} 1 changed",
              "the pick and the words come back: \(String(describing: picked)), \(second.card.replyField.string)", &ok)

        let third = Harness(json: optionsJSON(prompt: "Which palette for the menu bar?"), draftsFolder: drafts)
        defer { third.close() }
        check(third.card.questionViews.first?.cards.map(\.isSelected) == [false, false, false]
                && third.card.replyField.string.isEmpty,
              "a different question on the same call starts clean", &ok)
    }

    // MARK: 10 - the line (Phase 3)

    /// A task in flight in the fixture: a row with no card.
    private static let taskInFlight = "flight:grandline-vegapunk-phase0"

    /// An inbox with nothing in it.
    static let quietReceipts = #"{"schema": "fm-inbox-receipts.v1", "pending": [], "handled": [], "replies": [], "#
        + #""reply_cursor": ""}"#

    private static func noteRan(_ harness: Harness, _ index: Int, requestID: String, outcome: String = "created",
                                status: Int32 = 0, announced: String = "true") {
        let json = VegapunkLineSelfTest.noteJSON(id: "1797600700-box\(index)", requestID: requestID,
                                                 outcome: outcome, announced: announced)
        harness.writes.complete(index, with: VegapunkSnapshotSelfTest.exited(json, status: status))
    }

    private static func checkTheBoxAndItsKeys(_ ok: inout Bool) {
        print("\n-- the message box and its keys --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, receipts: VegapunkLineSelfTest.receiptsJSON)
        defer { harness.close() }
        let box = harness.box, window = harness.window, card = harness.card
        VegapunkSnapshotSelfTest.spin { box.roundViews.count == 2 }
        let shown = box.roundViews.map { $0.round.requestID ?? "" }
        check(shown == ["grandline:vegapunk:line:nowake", ""],
              "the box shows the last two notes outside a thread, oldest first, a terminal's too: \(shown)", &ok)
        let firstReply = box.roundViews.first?.replyLabel.stringValue ?? ""
        check(firstReply.contains("not woken") && box.roundViews.first.map { !$0.retryButton.isHidden } == true,
              "a note firstmate was not woken for says so, and offers Wake again: \(firstReply)", &ok)
        check(box.roundViews.last?.round.reply == .waiting
                && box.roundViews.last.map { $0.retryButton.isHidden } == true,
              "a note filed from a terminal waits, with no Wake again: it has no request id to send again", &ok)
        check(harness.page.debugFirstMate == .working, "a note waiting on the first mate keeps them working", &ok)

        window.makeFirstResponder(card)
        harness.key(34, "i")
        check(window.firstResponder === box.textView && box.words.isEmpty,
              "I from the card puts the cursor in the box, and types nothing", &ok)
        let plainI = keyEvent(34, "i", in: window)
        check(VegapunkController.isBoxKey(plainI), "fixture: a plain I is the box's key", &ok)
        for modifiers: NSEvent.ModifierFlags in [.command, .shift, .option, .control] {
            check(!VegapunkController.isBoxKey(keyEvent(34, "i", in: window, modifiers: modifiers)),
                  "I with \(modifiers.rawValue) is not the box's key", &ok)
        }

        // The field grows with its words, and shrinks back.
        let oneLine = box.well.frame.height
        harness.typeInBox("first line\nsecond line\nthird line")
        harness.settle()
        let threeLines = box.well.frame.height
        check(threeLines > oneLine + 10, "the field grows with its words: \(oneLine) to \(threeLines)", &ok)
        box.words = ""
        harness.settle()
        check(abs(box.well.frame.height - oneLine) <= 1, "and shrinks back: \(box.well.frame.height)", &ok)

        // Return sends one note, with the words on stdin and never in argv.
        let words = "What is left on the palette call?"
        harness.typeInBox(words)
        check(box.sendButton.isEnabled, "Send is on once there are words", &ok)
        harness.key(36, "\r")
        let first = harness.notes.first
        let id = first?.requestID ?? ""
        check(harness.notes.count == 1 && first?.body == words && id.hasPrefix(VegapunkNoteRequest.linePrefix),
              "Return files one note, with the words on stdin: \(harness.notes.map(\.requestID))", &ok)
        check(harness.writes.invocations.first.map { !$0.arguments.contains(words) } == true,
              "the words are never in argv", &ok)
        check(box.words == words && box.isSending && !box.sendButton.isEnabled
                && box.debugStatus == "Sending to the first mate\u{2026}",
              "while it runs the words stay and Send waits: \(box.debugStatus)", &ok)
        let kept = VegapunkDraftStore(directory: harness.draftsFolder)
            .draft(for: VegapunkController.lineDraftKey, question: "")
        check(kept?.requestID == id && kept?.reply == words,
              "the words and their request id are kept before the run, for a retry after a crash", &ok)
        harness.key(36, "\r")
        check(harness.notes.count == 1, "a second Return while it runs files nothing more", &ok)
        check(!AppSettings.shared.vegapunkAnswersCalls, "fixture: answering is off, and a note still went", &ok)

        let reads = harness.lines.invocations.count
        noteRan(harness, 0, requestID: id)
        VegapunkSnapshotSelfTest.spin { !box.isSending }
        check(box.words.isEmpty && box.debugStatus == "Sent. The first mate has your note.",
              "a sent note leaves the box and says so: \(box.debugStatus)", &ok)
        check(VegapunkDraftStore(directory: harness.draftsFolder)
                .draft(for: VegapunkController.lineDraftKey, question: "") == nil,
              "and its draft is gone", &ok)
        check(box.roundViews.last?.round.words == words && box.roundViews.last?.round.reply == .waiting,
              "the sent note is the newest round, waiting on the first mate", &ok)
        VegapunkSnapshotSelfTest.spin { harness.lines.invocations.count > reads }
        check(harness.lines.invocations.count > reads, "the inbox is read again after a send", &ok)

        window.makeFirstResponder(box.textView)
        harness.key(53, "\u{1B}")
        check(window.firstResponder === card, "Escape in the box gives the keyboard back to the card", &ok)
        check(!box.takesDictationKey, "the box takes the Dictation key only while it has the focus", &ok)

        // With no card open, Escape gives the keyboard to the selected row,
        // and I still reaches the box from there.
        check(harness.press(row: taskInFlight) && card.shown == nil,
              "fixture: a task in flight has no card", &ok)
        window.makeFirstResponder(box.textView)
        harness.key(53, "\u{1B}")
        let focused = window.firstResponder as? NSView
        check(focused is HoverHighlightView && focused?.isDescendant(of: harness.page.debugQueue) == true,
              "with no card, Escape gives the keyboard to the selected row: \(String(describing: focused))", &ok)
        harness.key(34, "i")
        check(window.firstResponder === box.textView, "and I from the row puts the cursor back in the box", &ok)
        window.makeFirstResponder(box.textView)
        check(box.takesDictationKey == window.isKeyWindow,
              "with the focus, it takes the key in the key window (this window is key: \(window.isKeyWindow))", &ok)
    }

    private static func checkANoteThatFails(_ ok: inout Bool) {
        print("\n-- a note that fails, a note not woken, and the lock --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let box = harness.box, window = harness.window
        let words = "Hold the palette until Friday."
        harness.typeInBox(words)
        harness.key(36, "\r")
        let failure = "fm-inbox: cannot write the inbox: no space left on device"
        harness.writes.complete(0, with: VegapunkSnapshotSelfTest.exited("", stderr: failure, status: 1))
        VegapunkSnapshotSelfTest.spin { !box.isSending }
        check(box.words == words && box.debugStatus.contains("no space left on device"),
              "a failure keeps the words and says what the script said: \(box.debugStatus)", &ok)
        window.makeFirstResponder(box.textView)
        harness.key(36, "\r")
        let notes = harness.notes
        check(notes.count == 2 && notes.last?.requestID == notes.first?.requestID,
              "the same words sent again keep their request id, so firstmate files one note", &ok)
        let id = notes.first?.requestID ?? ""

        noteRan(harness, 1, requestID: id, status: 3, announced: "false")
        VegapunkSnapshotSelfTest.spin { !box.isSending }
        check(box.words.isEmpty && box.debugStatus.contains("Wake again"),
              "saved but not woken: the words are filed, and it says how to wake them: \(box.debugStatus)", &ok)
        let round = box.roundViews.last
        check(round?.round.reply == .notWoken && round.map { !$0.retryButton.isHidden } == true,
              "the note offers Wake again", &ok)
        round?.retryButton.performClick(nil)
        check(harness.notes.count == 3 && harness.notes.last?.requestID == id && harness.notes.last?.body == words,
              "Wake again sends the same note under the same request id", &ok)
        noteRan(harness, 2, requestID: id, outcome: "replay")
        VegapunkSnapshotSelfTest.spin { box.debugStatus.contains("woken for") }
        check(box.debugStatus == "The first mate was woken for your note." && box.roundViews.last?.round.reply == .waiting,
              "a wake that went says so, and the note waits on the first mate: \(box.debugStatus)", &ok)

        harness.typeInBox("A new thought.")
        harness.key(36, "\r")
        check(harness.notes.count == 4 && harness.notes.last?.requestID != id, "new words are a new note", &ok)
        noteRan(harness, 3, requestID: harness.notes.last?.requestID ?? "")
        VegapunkSnapshotSelfTest.spin { !box.isSending }

        AppLockGate.shared.setLocked(true)
        harness.typeInBox("Sent while locked")
        harness.key(36, "\r")
        VegapunkSnapshotSelfTest.spin { !box.isSending }
        check(harness.notes.count == 4 && box.words == "Sent while locked"
                && box.debugStatus == VegapunkActions.NoteRefusal.locked.message,
              "a locked app files nothing and keeps the words (GL-09): \(box.debugStatus)", &ok)
        AppLockGate.shared.setLocked(false)
    }

    private static func checkTheThread(_ ok: inout Bool) {
        for scale: CGFloat in [1, 2] {
            print("\n-- a card's thread at \(Int(scale))x --")
            let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, backingScale: scale,
                                  receipts: VegapunkLineSelfTest.receiptsJSON)
            defer { harness.close() }
            let window = harness.window, card = harness.card, thread = harness.thread
            let row = harness.page.debugCardRow
            let pixel = 1 / window.backingScaleFactor
            check(window.backingScaleFactor == scale, "fixture: the window lays out at \(window.backingScaleFactor)x",
                  &ok)
            VegapunkSnapshotSelfTest.spin { row.isThreadOpen }
            check(card.shown?.taskID == palette && row.isThreadOpen && !thread.isHidden && thread.itemViews.count == 1,
                  "a call with a note about it opens its thread by itself", &ok)
            let item = thread.itemViews.first
            check(item?.round.reply == .waiting && item?.askLabel.stringValue.contains("Why warm and not cool?") == true
                    && item?.askLabel.stringValue.contains("About ") == false,
                  "the thread shows the captain's own words, waiting on the first mate", &ok)
            var arrangements: Set<Bool> = []
            for width: CGFloat in [800, 960, 1280, 1512.5, 1800] {
                window.setContentSize(NSSize(width: width, height: 1100))
                harness.settle()
                let content = window.contentView?.frame.size ?? .zero
                check(abs(content.width - width) <= pixel && abs(content.height - 1100) <= pixel,
                      "at \(width)pt the window keeps its size: \(content)", &ok)
                let beside = VegapunkCardRow.fitsBeside(width: row.bounds.width)
                arrangements.insert(beside)
                check(row.debugIsBeside == beside,
                      "at \(width)pt a \(row.bounds.width)pt row puts the thread \(beside ? "beside" : "under") the card",
                      &ok)
                let cardFrame = card.frame, threadFrame = thread.frame
                if beside {
                    check(abs(threadFrame.minX - cardFrame.maxX - VegapunkCardRow.gap) <= pixel
                            && abs(threadFrame.width - VegapunkThreadView.width) <= pixel
                            && abs(threadFrame.maxY - cardFrame.maxY) <= pixel
                            && abs(threadFrame.maxX - row.bounds.maxX) <= pixel,
                          "at \(width)pt the thread sits beside the card, tops level: \(cardFrame) \(threadFrame)", &ok)
                } else {
                    check(abs(cardFrame.minY - threadFrame.maxY - VegapunkCardRow.gap) <= pixel
                            && abs(threadFrame.width - row.bounds.width) <= pixel
                            && abs(cardFrame.width - row.bounds.width) <= pixel,
                          "at \(width)pt the thread sits under the card, as wide: \(cardFrame) \(threadFrame)", &ok)
                }
                let room = row.bounds.insetBy(dx: -pixel, dy: -pixel)
                check(room.contains(cardFrame) && room.contains(threadFrame), "at \(width)pt the row holds both", &ok)
            }
            check(arrangements == [true, false], "fixture: the widths put the thread both beside and under", &ok)

            window.setContentSize(NSSize(width: 1800, height: 1100))
            harness.settle()
            thread.collapseButton.performClick(nil)
            harness.settle()
            check(!row.isThreadOpen && thread.isHidden && window.firstResponder === card
                    && abs(card.frame.maxX - row.bounds.maxX) <= pixel,
                  "closing the thread gives the card the row and the keyboard back", &ok)
            harness.page.debugRefreshButton.performClick(nil)
            harness.snapshots.complete(1, with: VegapunkSnapshotSelfTest.exited(VegapunkSnapshotSelfTest.fullJSON))
            VegapunkSnapshotSelfTest.spin { !harness.source.isReading }
            check(!row.isThreadOpen, "a thread the captain closed stays closed through a refresh", &ok)

            window.makeFirstResponder(card)
            harness.key(36, "\r")
            check(row.isThreadOpen && window.firstResponder === thread.replyField.textView,
                  "Return on the card opens its thread with the cursor in the reply", &ok)
            thread.replyField.textView.insertText("Is B still open?",
                                                  replacementRange: NSRange(location: NSNotFound, length: 0))
            harness.key(36, "\r")
            let note = harness.notes.last
            check(harness.notes.count == 1 && note?.requestID.hasPrefix(VegapunkNoteRequest.threadPrefix) == true
                    && note?.body.hasPrefix("About \(palette): ") == true
                    && note?.body.hasSuffix("\n\nIs B still open?") == true,
                  "Return in the thread files a note about this call: \(note?.body ?? "none")", &ok)
            noteRan(harness, 0, requestID: note?.requestID ?? "")
            VegapunkSnapshotSelfTest.spin { !thread.isSending }
            check(thread.words.isEmpty && thread.debugStatus == "Sent. The first mate has your note."
                    && thread.itemViews.count == 2,
                  "a sent reply leaves the field and joins the thread: \(thread.debugStatus)", &ok)
            check(card.shown?.taskID == palette
                    && harness.writes.invocations.allSatisfy { $0.arguments.dropFirst().first == "note" },
                  "a reply decides nothing: the card stays, and nothing but a note ran", &ok)
            window.makeFirstResponder(thread.replyField.textView)
            harness.key(53, "\u{1B}")
            check(window.firstResponder === card, "Escape in the thread gives the keyboard back to the card", &ok)
        }
    }

    private static func checkTheBoxLayout(_ ok: inout Bool) {
        for scale: CGFloat in [1, 2] {
            print("\n-- the message box's frames at \(Int(scale))x --")
            let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, backingScale: scale)
            defer { harness.close() }
            let box = harness.box, window = harness.window, column = box.debugColumn
            let pixel = 1 / window.backingScaleFactor
            check(window.backingScaleFactor == scale, "fixture: the window lays out at \(window.backingScaleFactor)x",
                  &ok)
            guard let pane = box.superview else {
                fail("the box is not in the page", &ok)
                continue
            }
            let sizes = [NSSize(width: 960, height: 1100), NSSize(width: 1512.5, height: 900),
                         NSSize(width: 1800, height: 620)]
            for size in sizes {
                window.setContentSize(size)
                harness.settle()
                let content = window.contentView?.frame.size ?? .zero
                check(abs(content.width - size.width) <= pixel && abs(content.height - size.height) <= pixel,
                      "at \(size) the window keeps its size: \(content)", &ok)
                let boxInWindow = box.convert(box.bounds, to: nil)
                let paneInWindow = pane.convert(pane.bounds, to: nil)
                check(abs(boxInWindow.minY - paneInWindow.minY) <= pixel
                        && abs(boxInWindow.width - paneInWindow.width) <= pixel,
                      "at \(size) the box sits across the foot of the content pane: \(boxInWindow) in \(paneInWindow)",
                      &ok)
                check(box.frame.height > 0 && box.frame.height <= pane.bounds.height * VegapunkController.lineShare + pixel,
                      "at \(size) the box takes at most its share of the pane: \(box.frame.height)", &ok)
                let margins = HelmSplitPage.horizontalMargins(for: .centered)
                let expected = min(VegapunkLineView.maximumWidth, box.bounds.width - margins)
                check(abs(column.frame.width - expected) <= pixel && abs(column.frame.midX - box.bounds.midX) <= pixel,
                      "at \(size) the column is \(column.frame.width)pt (expected \(expected)), centred: "
                        + "\(column.frame.midX) against \(box.bounds.midX)", &ok)
                // The well fits its placeholder to the field it ends up in,
                // not to the width its first layout pass saw.
                let placeholder = box.well.debugPlaceholderLabel
                let whole = placeholder.fittingSize.width
                let room = box.textView.bounds.width
                check(room > whole + 24, "fixture: at \(size) the field has room for the whole placeholder", &ok)
                check(placeholder.frame.width + 0.5 >= whole,
                      "at \(size) the placeholder is whole: \(placeholder.frame.width) of \(whole) in a \(room)pt field",
                      &ok)
                let clip = box.textView.enclosingScrollView?.contentView.frame.width ?? 0
                check(clip > 0 && abs(box.textView.frame.width - clip) <= pixel,
                      "at \(size) the text is as wide as the field shows: \(box.textView.frame.width) in \(clip)", &ok)
            }

            // A long line wraps at the field's edge, and the field never
            // scrolls sideways to show its end.
            window.setContentSize(NSSize(width: 1280, height: 1100))
            harness.typeInBox("A single long line that should wrap at the field's visible edge and never run under "
                              + "the microphone or the send button, however long it gets in the end.")
            harness.settle()
            let text = box.textView
            let field = text.enclosingScrollView?.contentView
            let used = text.layoutManager.flatMap { manager in
                text.textContainer.map { manager.usedRect(for: $0).width }
            } ?? 0
            let shown = field?.bounds ?? .zero
            check(used > 100 && used <= shown.width + 0.5 && abs(shown.minX) <= 0.5,
                  "a long line wraps inside the field: \(used)pt of text in \(shown)", &ok)
            box.words = ""
            harness.settle()

            // Long rounds on a short window scroll, newest in view, and the
            // window never grows for them.
            window.setContentSize(NSSize(width: 1280, height: 620))
            let long = String(repeating: "A long reply that goes on about the palette and the lock screen. ", count: 6)
            let rounds = (0..<2).map { index in
                VegapunkRound(id: "long-\(index)", kind: .note, words: long, at: Date(), taskID: nil, requestID: nil,
                              reply: .replied(long, at: Date(), isNew: false))
            }
            box.showRounds(rounds)
            harness.settle()
            let scroll = box.debugRoundsScroll
            let document = scroll.documentView?.frame.height ?? 0
            let content = window.contentView?.frame.size ?? .zero
            check(abs(content.height - 620) <= pixel, "long rounds never make the window taller: \(content)", &ok)
            check(box.frame.height <= pane.bounds.height * VegapunkController.lineShare + pixel,
                  "the box keeps to its share with long rounds: \(box.frame.height) of \(pane.bounds.height)", &ok)
            check(scroll.frame.height > 0 && scroll.frame.height + pixel < document,
                  "the rounds scroll inside the box: \(scroll.frame.height) of \(document)", &ok)
            if let newest = box.roundViews.last, let documentView = scroll.documentView {
                let visible = scroll.contentView.documentVisibleRect
                let frame = newest.convert(newest.bounds, to: documentView)
                check(visible.minY <= frame.minY + pixel && frame.minY < visible.maxY,
                      "the newest round is the one in view: \(frame) in \(visible)", &ok)
            } else {
                fail("the long rounds were not drawn", &ok)
            }

            // On a tall window the share has room to spare, and the rounds
            // stop at their own height instead of taking the page.
            window.setContentSize(NSSize(width: 1280, height: 1100))
            harness.settle()
            let tall = window.contentView?.frame.size ?? .zero
            let share = pane.bounds.height * VegapunkController.lineShare
            check(abs(tall.height - 1100) <= pixel, "long rounds on a tall window keep its size: \(tall)", &ok)
            check(document > VegapunkLineView.roundsMaximumHeight + 40 && box.frame.height + 40 < share,
                  "fixture: the rounds are taller than their cap, and the share is not what binds", &ok)
            check(abs(scroll.frame.height - VegapunkLineView.roundsMaximumHeight) <= pixel,
                  "on a tall window long rounds stop at \(VegapunkLineView.roundsMaximumHeight)pt: "
                    + "\(scroll.frame.height)", &ok)
        }
    }

    private static func checkTheBoxRecords(_ ok: inout Bool) {
        print("\n-- dictation into the box --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let box = harness.box, engine = harness.boxEngine, page = harness.page
        let dictation = page.debugDictation
        VegapunkSnapshotSelfTest.spin { page.debugFirstMate == .idle }
        check(page.debugFirstMate == .idle, "fixture: a quiet inbox leaves the first mate idle", &ok)
        harness.typeInBox("Note:")
        box.talkButton.performClick(nil)
        check(engine.targets.count == 1 && dictation.isRecording && box.isRecording
                && box.talkButton.symbolName == "stop.fill" && box.debugFootnote == "Listening\u{2026}",
              "the microphone records into the box and says so: \(box.debugFootnote)", &ok)
        check(page.debugFirstMate == .listening, "the island's first mate listens while the box records", &ok)
        dictation.dictationHeard("ship the palette")
        check(box.debugFootnote == "Listening: \u{2026}ship the palette", "the line under the box shows what is heard",
              &ok)
        box.talkButton.performClick(nil)
        check(engine.stops == 1 && box.debugFootnote.hasPrefix("Writing down"), "a second press stops it", &ok)
        dictation.dictationDelivered("ship the palette")
        check(box.words == "Note: ship the palette" && !box.isRecording && box.talkButton.symbolName == "mic",
              "the words go in at the cursor, with a space: \(box.words)", &ok)
        check(page.debugFirstMate == .idle && harness.notes.isEmpty,
              "the first mate is idle again, and nothing was sent: the captain reads the words first", &ok)

        AppLockGate.shared.setLocked(true)
        box.talkButton.performClick(nil)
        check(engine.targets.count == 1 && box.debugStatus == VegapunkLineDictation.Refusal.locked.message,
              "a locked app records nothing, and says why: \(box.debugStatus)", &ok)
        AppLockGate.shared.setLocked(false)

        box.talkButton.performClick(nil)
        check(engine.targets.count == 2 && dictation.isRecording, "fixture: a second recording runs", &ok)
        page.viewWillDisappear()
        page.viewDidDisappear()
        check(engine.stops == 2 && dictation.state == .finishing, "the page leaving the screen stops the microphone",
              &ok)
        dictation.dictationDelivered("")
        page.viewWillAppear()
    }

    // MARK: 11 - Phase 4, the merge card

    static let fakeGh = "/opt/fake/gh"
    private static let mergeTask = VegapunkCardSelfTest.mergeTask
    private static let mergeURL = VegapunkCardSelfTest.mergeURL
    private static let mergeRow = "flight:\(VegapunkCardSelfTest.mergeTask)"
    private static let refusedMerge = "fm-pr-merge: refusing: required check build is not green at head"

    /// gh's reply for the fixture's pull request: its one check concluded
    /// `conclusion`, or still running when nil.
    static func prReply(_ conclusion: String?, body: String = "") -> String {
        let check = conclusion.map { "{\"name\": \"build\", \"conclusion\": \"\($0)\", \"status\": \"COMPLETED\"}" }
            ?? "{\"name\": \"build\", \"conclusion\": \"\", \"status\": \"IN_PROGRESS\"}"
        let encoded = (try? JSONEncoder().encode(body)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
        return "{\"number\": 662, \"title\": \"Vegapunk phase 0\", \"url\": \"\(mergeURL)\", \"state\": \"OPEN\", "
            + "\"isDraft\": false, \"additions\": 1204, \"deletions\": 38, \"reviewDecision\": \"APPROVED\", "
            + "\"mergeable\": \"MERGEABLE\", \"statusCheckRollup\": [\(check)], \"body\": \(encoded)}"
    }

    static let storyBody = "## Summary\n- The merge card, the Log Pose and the wheel.\n\n## Reason\n"
        + "The captain asked for Phase 4.\n\n## Testing\nThree suites.\n\n## Not verified\nThe live merge."

    /// The merge card's harness: the fixture with the in-flight task done,
    /// its row picked. Nil when the fixture drifted.
    private static func mergeHarness(risk: String? = nil, backingScale: CGFloat? = nil,
                                     _ ok: inout Bool) -> Harness? {
        guard let json = VegapunkCardSelfTest.mergeJSON(risk: risk) else {
            fail("fixture: the merge fixture's anchors drifted", &ok)
            return nil
        }
        let harness = Harness(json: json, backingScale: backingScale)
        guard harness.press(row: mergeRow), harness.card.shown?.merges == true else {
            fail("the merge row could not be picked, or opened no merge card", &ok)
            harness.close()
            return nil
        }
        return harness
    }

    /// The pull request reads started so far.
    private static func reads(_ harness: Harness) -> [Int] {
        harness.writes.invocations.indices.filter { harness.writes.invocations[$0].executable == fakeGh }
    }

    /// The merges started so far.
    private static func merges(_ harness: Harness) -> [Int] {
        harness.writes.invocations.indices.filter {
            harness.writes.invocations[$0].arguments.first?.hasSuffix("/\(VegapunkActions.mergeScriptName)") == true
        }
    }

    /// Answers the latest pull request read with `reply`.
    private static func answerRead(_ harness: Harness, _ reply: String) {
        guard let index = reads(harness).last else { return }
        harness.writes.complete(index, with: VegapunkSnapshotSelfTest.exited(reply))
        VegapunkSnapshotSelfTest.spin { harness.card.pullRequest != .reading }
        harness.settle()
    }

    private static func mergeButton(_ card: VegapunkCardView) -> HelmButton? {
        guard let index = card.shown?.actions.firstIndex(where: { $0.role == .merge }),
              card.buttons.indices.contains(index) else { return nil }
        return card.buttons[index]
    }

    private static func readButton(_ card: VegapunkCardView) -> HelmButton? {
        guard let index = card.shown?.actions.firstIndex(where: { $0.role == .readChecks }),
              card.buttons.indices.contains(index) else { return nil }
        return card.buttons[index]
    }

    private static func checkTheMergeCardDrawn(_ ok: inout Bool) {
        print("\n-- the merge card, as drawn --")
        guard let harness = mergeHarness(&ok) else { return }
        defer { harness.close() }
        let card = harness.card
        check(card.debugStamp == "Decision" && card.debugStampDetail == "\(mergeTask) \u{00B7} claude"
                && card.debugHeadline == "Vegapunk phase 0, the desk" && card.debugMergeShown,
              "a decision from the crewmate, with its story and its strip: \(card.debugStampDetail)", &ok)
        check(card.debugButtonTitles == ["Read the checks again", "Merge the pull request"]
                && card.debugKeys == ["", ""],
              "two buttons and no key at all: \(card.debugKeys)", &ok)
        check(lines(card) == [" fm-pr-merge.sh \(mergeTask) \(mergeURL)"]
                && card.commandBox.debugCaption.hasPrefix("One click on \u{201C}Merge the pull request\u{201D} runs this, "
                    + "once."),
              "the box shows the one command a click runs, with no key beside it: \(lines(card))", &ok)
        check(reads(harness).count == 1 && card.pullRequest == .reading && merges(harness).isEmpty,
              "opening the card reads its pull request once, and runs nothing else", &ok)
        if let one = reads(harness).first.map({ harness.writes.invocations[$0] }) {
            check(one.arguments == VegapunkPullRequestReader.arguments(url: mergeURL),
                  "the read is gh pr view on its own URL: \(one.arguments)", &ok)
        }
        check(card.debugButtonsEnabled == [false, false] && card.mergeStrip.debugChecks == "Reading checks\u{2026}"
                && card.mergeStrip.debugGate.hasPrefix("Reading the pull request on GitHub"),
              "while it reads, nothing can merge, and the strip says what it waits for: \(card.debugButtonsEnabled)",
              &ok)
        check(card.mergeStrip.debugLink == "Pull request #662" && card.mergeStrip.debugRisk == "Risk: Not declared"
                && card.mergeStrip.debugCount == "grand-line",
              "the link, the repository and the risk line are there before anything is read, with no line count: "
                + "\(card.mergeStrip.debugCount)", &ok)
        check(!harness.page.debugAnsweringNoticeShown && !AppSettings.shared.vegapunkAnswersCalls,
              "answering stays off, and a merge card does not ask for it", &ok)
        answerRead(harness, prReply("SUCCESS", body: storyBody))
        check(card.mergeStory.debugWhy == "The captain asked for Phase 4."
                && card.mergeStory.debugWhatChanged == "\u{2022} The merge card, the Log Pose and the wheel."
                && card.mergeStory.checkedFold.debugText.isEmpty && !card.mergeStory.checkedFold.isHidden,
              "the story from its description, the folds closed: \(card.mergeStory.debugWhy)", &ok)
        card.mergeStory.checkedFold.button.performClick(nil)
        check(card.mergeStory.checkedFold.debugText == "Three suites.", "a fold opens on a click", &ok)
        check(card.mergeStrip.debugChecks == "Checks passed" && card.mergeStrip.debugReview == "Review: approved"
                && card.mergeStrip.debugCount == "grand-line \u{00B7} +1,204 \u{2212}38",
              "the strip: the checks, the review and the forge's count: \(card.mergeStrip.debugCount)", &ok)
        var opened: [URL] = []
        WebNavigationPolicy.openerForTests = { opened.append($0) }
        defer { WebNavigationPolicy.openerForTests = nil }
        card.mergeStrip.linkButton.performClick(nil)
        check(opened == [URL(string: mergeURL)].compactMap { $0 } && merges(harness).isEmpty,
              "the link opens the pull request, and merges nothing", &ok)
    }

    /// How many pixels of `view`, as drawn, sit within `tolerance` of one of
    /// `colors`, compared in the rep's own colour space (AGENTS.md).
    /// Where a view's painted ink starts, in points from its leading edge:
    /// the first pixel column holding anything more than a faint edge.
    private static func inkStart(of view: NSView) -> CGFloat? {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds), view.bounds.width > 0 else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        let scale = CGFloat(rep.pixelsWide) / view.bounds.width
        for x in 0..<rep.pixelsWide {
            for y in 0..<rep.pixelsHigh {
                if let sample = rep.colorAt(x: x, y: y), sample.alphaComponent > 0.3 { return CGFloat(x) / scale }
            }
        }
        return nil
    }

    private static func pixels(of view: NSView, near colors: [NSColor], tolerance: CGFloat = 0.06) -> Int {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return -1 }
        view.cacheDisplay(in: view.bounds, to: rep)
        let targets = colors.compactMap { $0.usingColorSpace(rep.colorSpace) }
        guard targets.count == colors.count else { return -1 }
        var count = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let sample = rep.colorAt(x: x, y: y), sample.alphaComponent > 0.5 else { continue }
                let near = targets.contains { target in
                    abs(sample.redComponent - target.redComponent) < tolerance
                        && abs(sample.greenComponent - target.greenComponent) < tolerance
                        && abs(sample.blueComponent - target.blueComponent) < tolerance
                }
                if near { count += 1 }
            }
        }
        return count
    }

    private static func checkNotDeclaredIsPainted(_ ok: inout Bool) {
        print("\n-- not declared is painted as not declared: no needle, no dot, no tint (GL-14) --")
        let theme = ThemeManager.shared.theme
        let window = OffScreenProbe.window(width: 700, height: 360, backingScale: 1)
        defer { window.close() }
        let instruments = VegapunkRiskInstruments()
        instruments.translatesAutoresizingMaskIntoConstraints = true
        instruments.frame = NSRect(x: 0, y: 0, width: 640, height: 320)
        window.contentView?.addSubview(instruments)
        let tints = [HelmTint.good, .warn, .critical].map { HelmTheme.nsColor($0.hex(in: theme)) }
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        func distance(_ a: NSColor, _ b: NSColor) -> CGFloat {
            let x = HelmContrast.components(a)
            let y = HelmContrast.components(b)
            return CGFloat(max(abs(x.0 - y.0), abs(x.1 - y.1), abs(x.2 - y.2)))
        }
        guard distance(ink, muted) > 0.15, tints.allSatisfy({ distance($0, muted) > 0.15 && distance($0, ink) > 0.15 })
        else {
            fail("fixture: the theme's ink, muted ink and tints are too close for a pixel count to tell apart", &ok)
            return
        }
        instruments.configure(nil, theme: theme)
        instruments.layoutSubtreeIfNeeded()
        let emptyTint = pixels(of: instruments.wheel, near: tints) + pixels(of: instruments.pose, near: tints)
        let emptyNeedle = pixels(of: instruments.pose, near: [ink])
        check(instruments.debugPoseWord == "Not declared" && instruments.debugWheelCaption == "Not declared"
                && instruments.pose.debugNeedleTurn == nil && instruments.wheel.dots.isEmpty,
              "both instruments say Not declared, with no needle and no dot", &ok)
        check(emptyTint == 0 && emptyNeedle == 0,
              "and none is painted: \(emptyTint) tinted pixel(s), \(emptyNeedle) needle pixel(s)", &ok)
        check(instruments.noteText.hasPrefix("The crewmate declared no risk"),
              "the note line says why they are empty: \(instruments.noteText)", &ok)
        check(instruments.pose.accessibilityLabel() == "Undo gauge: not declared"
                && instruments.pose.accessibilityRole() == .staticText,
              "VoiceOver hears not declared, and no button to press", &ok)

        guard let data = VegapunkCardSelfTest.fullRisk.data(using: .utf8),
              let risk = try? JSONDecoder().decode(VegapunkRisk.self, from: data) else {
            fail("fixture: the statement did not decode", &ok)
            return
        }
        instruments.configure(risk, theme: theme)
        instruments.layoutSubtreeIfNeeded()
        let fullTint = pixels(of: instruments.wheel, near: tints) + pixels(of: instruments.pose, near: tints)
        let fullNeedle = pixels(of: instruments.pose, near: [ink])
        check(fullTint > 100 && fullNeedle > 20,
              "fixture: a declared statement paints tinted dots and a needle the same count can see: "
                + "\(fullTint) and \(fullNeedle)", &ok)
        check(instruments.wheel.dots.count == 7 && instruments.pose.debugNeedleTurn == 0
                && instruments.debugPoseWord == "Needs a step"
                && instruments.debugWheelCaption == "Seven readings, by the crewmate",
              "declared: seven dots, the needle up on needs a step: \(instruments.debugPoseWord)", &ok)
        let lows = VegapunkRisk(readings: [.undo: .init(level: .low, why: nil)])
        instruments.configure(lows, theme: theme)
        instruments.layoutSubtreeIfNeeded()
        let hub = instruments.wheel.hub
        let inner = instruments.wheel.dots.first.map { hypot($0.frame.midX - hub.x, $0.frame.midY - hub.y) } ?? 0
        check(instruments.wheel.dots.count == 1 && abs(inner - VegapunkRiskWheelView.rings[0]) < 1
                && (instruments.pose.debugNeedleTurn ?? 0) < -45,
              "one reading is one dot, on the inner ring, and the needle leans to easy: \(inner)", &ok)
        // Back to nothing declared on the same instruments, as the card does
        // when the captain moves from a task with a statement to one without.
        instruments.configure(nil, theme: theme)
        instruments.layoutSubtreeIfNeeded()
        let againTint = pixels(of: instruments.wheel, near: tints) + pixels(of: instruments.pose, near: tints)
        let againNeedle = pixels(of: instruments.pose, near: [ink])
        check(instruments.wheel.dots.isEmpty && instruments.pose.debugNeedleTurn == nil && againTint == 0
                && againNeedle == 0 && instruments.debugPoseWord == "Not declared",
              "back to nothing declared, nothing stays drawn: \(instruments.wheel.dots.count) dot(s), "
                + "\(againTint) tinted and \(againNeedle) needle pixel(s)", &ok)
    }

    private static func checkMergeWaitsForGreen(_ ok: inout Bool) {
        print("\n-- the Merge button waits for green checks --")
        guard let harness = mergeHarness(&ok) else { return }
        defer { harness.close() }
        let card = harness.card
        answerRead(harness, prReply("FAILURE"))
        check(card.debugButtonsEnabled == [true, false] && card.mergeStrip.debugChecks == "Checks failing"
                && card.mergeStrip.debugGate.contains("Its checks are failing")
                && card.mergeStrip.debugGate.contains("Failing: build."),
              "red: off, and the failing check is named: \(card.mergeStrip.debugGate)", &ok)
        mergeButton(card)?.performClick(nil)
        check(merges(harness).isEmpty, "a click on the off button runs nothing", &ok)
        readButton(card)?.performClick(nil)
        check(reads(harness).count == 2 && card.debugButtonsEnabled == [false, false],
              "Read the checks again reads once more, and both wait for it", &ok)
        answerRead(harness, prReply(nil))
        check(card.debugButtonsEnabled == [true, false] && card.mergeStrip.debugChecks == "Checks running"
                && card.mergeStrip.debugGate.contains("still running"),
              "pending: still off: \(card.mergeStrip.debugGate)", &ok)
        readButton(card)?.performClick(nil)
        answerRead(harness, prReply("SUCCESS"))
        check(card.debugButtonsEnabled == [true, true] && card.mergeGate == .ready
                && card.mergeStrip.debugGate.contains("fm-pr-merge.sh reads them again before it merges"),
              "green: on, and the strip says the script checks again: \(card.mergeStrip.debugGate)", &ok)
        readButton(card)?.performClick(nil)
        check(card.debugButtonsEnabled == [false, false], "a new read turns it off until it answers", &ok)
        harness.writes.complete(reads(harness).last ?? 0,
                                with: VegapunkSnapshotSelfTest.exited("", stderr: "HTTP 502", status: 1))
        VegapunkSnapshotSelfTest.spin { card.pullRequest != .reading }
        check(card.debugButtonsEnabled == [true, false] && card.mergeStrip.debugChecks == "Checks not read"
                && card.mergeStrip.debugGate.contains("gh said: HTTP 502"),
              "a read that fails is not green, and says what gh said: \(card.mergeStrip.debugGate)", &ok)
        check(merges(harness).isEmpty, "nothing merged along the way", &ok)
    }

    private static func checkNoKeyMerges(_ ok: inout Bool) {
        print("\n-- no key merges: ⌘1 to ⌘4, Return and Space --")
        guard let harness = mergeHarness(&ok) else { return }
        defer { harness.close() }
        let card = harness.card
        answerRead(harness, prReply("SUCCESS"))
        guard card.debugButtonsEnabled == [true, true], let merge = mergeButton(card), let read = readButton(card) else {
            fail("fixture: the Merge button is not on with green checks, so the keys would prove nothing", &ok)
            return
        }
        harness.window.makeFirstResponder(card)
        check(card.ownsFocus, "fixture: the card has the keys", &ok)
        for digit in 1...4 {
            harness.command(digit)
            harness.settle()
        }
        check(merges(harness).isEmpty, "⌘1 to ⌘4 merge nothing", &ok)
        var threads = 0
        let opened = card.onOpenThread
        card.onOpenThread = { threads += 1; opened?() }
        harness.window.makeFirstResponder(card)
        harness.key(36, "\r")
        harness.window.makeFirstResponder(card)
        harness.key(49, " ")
        check(merges(harness).isEmpty && threads == 1,
              "Return opens the thread, as on every card, and Space does nothing: \(threads)", &ok)
        check(merge.refusesFirstResponder && !merge.acceptsFirstResponder && !merge.canBecomeKeyView,
              "the Merge button never takes the focus, so Tab never lands on it", &ok)
        check(!read.refusesFirstResponder,
              "fixture: the card's other button is an ordinary one, so the difference is Merge's own", &ok)
        // Even made first responder by code, as no person can, Space on it
        // merges nothing. Here AppKit hands Space up to the card rather than
        // pressing the button, so the press a focused button makes of Space
        // (with Full Keyboard Access on) is delivered too: measured, the
        // Space alone stays green with the card's focus guard deleted.
        harness.window.makeFirstResponder(merge)
        if harness.window.firstResponder === merge {
            harness.key(49, " ")
            merge.performClick(nil)
            harness.settle()
            check(merges(harness).isEmpty, "Space, or any press, on a Merge button that holds the focus merges nothing",
                  &ok)
        } else {
            print("note: the Merge button refused the focus even from code, so no press can arrive through it")
        }
        harness.window.makeFirstResponder(card)
        check(merge.keyEquivalent.isEmpty && harness.window.defaultButtonCell == nil,
              "and it is no window's default button", &ok)
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: harness.window.windowNumber, context: nil, eventNumber: 0,
                                      clickCount: 1, pressure: 1)
        check(!merge.acceptsFirstMouse(for: down),
              "a click that brings the window forward only brings it forward: it never merges", &ok)
        // The option is one override on the app's one button, so a slip that
        // declined it everywhere would make every other button need two clicks.
        check(read.acceptsFirstMouse(for: down),
              "and the card's other button still takes that click, so declining it is Merge's alone", &ok)
        check(merges(harness).isEmpty, "nothing merged", &ok)
    }

    private static func checkOneClickMergesOnce(_ ok: inout Bool) {
        print("\n-- one click runs fm-pr-merge.sh once, with the task id --")
        guard let harness = mergeHarness(&ok) else { return }
        defer { harness.close() }
        let card = harness.card
        answerRead(harness, prReply("SUCCESS"))
        guard let merge = mergeButton(card), merge.isEnabled else {
            fail("fixture: the Merge button is off with green checks", &ok)
            return
        }
        let logged = FleetLogStore.shared.events().filter { $0.kind == .merge && $0.reference == mergeURL }.count
        let fleetReads = harness.snapshots.invocations.count
        merge.performClick(nil)
        harness.settle()
        let run = FleetDataSource.mergeRun(taskID: mergeTask, url: mergeURL, home: harness.home)
        check(merges(harness).count == 1, "one click is one run", &ok)
        if let index = merges(harness).first {
            let one = harness.writes.invocations[index]
            check(one.executable == run.executable && one.arguments == run.arguments && one.cwd == run.cwd
                    && one.timeout == run.timeout,
                  "it is the run Review makes, with the task id (GL-38): \(one.arguments.dropFirst())", &ok)
        }
        check(card.debugButtonsEnabled == [false, false] && card.debugStatus == "Merging with fm-pr-merge.sh\u{2026}",
              "while it runs, both buttons are off and the card says so", &ok)
        merge.performClick(nil)
        check(merges(harness).count == 1, "a second click while it runs starts nothing", &ok)
        // Away to another card and back while it runs: the card still says
        // it is merging, and its button stays off.
        if harness.press(row: "landed:grandline-whiteboard-sync"), harness.press(row: mergeRow) {
            check(card.debugButtonsEnabled.last == false && card.debugStatus == "Merging with fm-pr-merge.sh\u{2026}",
                  "back on the card while it merges, it still says so, and Merge stays off: \(card.debugStatus)", &ok)
            mergeButton(card)?.performClick(nil)
            check(merges(harness).count == 1, "and a click on it starts nothing", &ok)
        } else {
            fail("fixture: another row could not be picked, or the merge row picked again", &ok)
        }
        harness.writes.complete(merges(harness).first ?? 0, with: VegapunkSnapshotSelfTest.exited("merged"))
        VegapunkSnapshotSelfTest.spin { card.settled }
        harness.settle()
        check(card.settled && card.debugStatus == "Merged. fm-pr-merge.sh merged pull request #662.",
              "exit 0 settles the card: \(card.debugStatus)", &ok)
        check(card.debugButtonsEnabled.last == false, "a settled card cannot merge again", &ok)
        merge.performClick(nil)
        check(merges(harness).count == 1, "and a click on it runs nothing", &ok)
        check(FleetLogStore.shared.events().filter { $0.kind == .merge && $0.reference == mergeURL }.count == logged + 1,
              "the merge is in the captain's log, as Review's is", &ok)
        check(reads(harness).count == 2 && harness.snapshots.invocations.count == fleetReads + 1,
              "the pull request and the fleet are read again", &ok)
    }

    private static func checkAMergeThatIsRefused(_ ok: inout Bool) {
        print("\n-- the script's refusal, as printed, and the lock --")
        guard let harness = mergeHarness(&ok) else { return }
        defer { harness.close() }
        let card = harness.card
        answerRead(harness, prReply("SUCCESS"))
        mergeButton(card)?.performClick(nil)
        harness.writes.complete(merges(harness).first ?? 0,
                                with: VegapunkSnapshotSelfTest.exited("", stderr: refusedMerge, status: 3))
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
        harness.settle()
        check(!card.settled && card.debugStatus == "Not merged. fm-pr-merge.sh said: \(refusedMerge)",
              "the refusal as the script printed it, and the card stays: \(card.debugStatus)", &ok)
        check(card.pullRequest == .reading && card.debugButtonsEnabled == [false, false] && reads(harness).count == 2,
              "and the pull request is read again before another try", &ok)
        answerRead(harness, prReply("SUCCESS"))
        AppLockGate.shared.setLocked(true)
        mergeButton(card)?.performClick(nil)
        check(merges(harness).count == 1 && card.debugStatus == VegapunkActions.Refusal.mergeLocked.message,
              "a locked app refuses the click, with nothing run: \(card.debugStatus)", &ok)
        AppLockGate.shared.setLocked(false)
        // VoiceOver's press is the click's equivalent, not a key: it merges,
        // once, through the same gate.
        _ = mergeButton(card)?.accessibilityPerformPress()
        check(merges(harness).count == 2,
              "unlocked, VoiceOver's press on the button runs it once: \(merges(harness).count) run(s)", &ok)
    }

    /// `view`'s frame in `card`'s coordinates.
    private static func frame(_ view: NSView, in card: NSView) -> NSRect { card.convert(view.bounds, from: view) }

    private static func checkTheMergeCardLayout(_ ok: inout Bool) {
        print("\n-- the merge card's layout, at 1x and 2x --")
        for scale in [CGFloat(1), 2] {
            guard let harness = mergeHarness(risk: VegapunkCardSelfTest.fullRisk, backingScale: scale, &ok) else {
                continue
            }
            defer { harness.close() }
            let card = harness.card
            let before = harness.window.frame
            answerRead(harness, prReply("SUCCESS", body: storyBody))
            card.mergeStory.checkedFold.button.performClick(nil)
            card.mergeStory.notDoneFold.button.performClick(nil)
            harness.settle()
            check(harness.window.frame == before && harness.window.backingScaleFactor == scale,
                  "\(Int(scale))x: the window never grows for the card: \(harness.window.frame.size)", &ok)
            let strip = frame(card.mergeStrip, in: card)
            let footer = frame(card.debugFooter, in: card)
            let gap = card.isFlipped ? footer.minY - strip.maxY : strip.minY - footer.maxY
            check(gap >= 0 && gap <= HelmMetrics.s4,
                  "\(Int(scale))x: the strip sits directly over the buttons: a \(gap)pt gap", &ok)
            let body = frame(card.commandBox, in: card)
            for (name, view) in [("story", card.mergeStory as NSView), ("strip", card.mergeStrip),
                                 ("footer", card.debugFooter)] {
                let rect = frame(view, in: card)
                check(rect.minX >= body.minX - 0.5 && rect.maxX <= body.maxX + 0.5 && rect.width > 200,
                      "\(Int(scale))x: the \(name) keeps to the card's column: \(rect.minX)-\(rect.maxX) in "
                        + "\(body.minX)-\(body.maxX)", &ok)
            }
            let instruments = card.mergeStory.instruments
            let inside = instruments.bounds.insetBy(dx: -0.5, dy: -0.5)
            check(instruments.plan.sideBySide && inside.contains(instruments.pose.frame)
                    && inside.contains(instruments.wheel.frame),
                  "\(Int(scale))x: the Log Pose and the wheel side by side, inside their row", &ok)
            // The note's words on the column's edges, as the words above and
            // below it are, rather than its text field's frame.
            let note = instruments.debugNoteFrame
            check(abs(note.minX) <= 0.5 && abs(note.maxX - instruments.bounds.width) <= 0.5,
                  "\(Int(scale))x: the instruments' note keeps to the column's edges: \(note.minX)-\(note.maxX) "
                    + "in \(instruments.bounds.width)", &ok)
            let wheel = instruments.wheel
            let wheelBounds = wheel.bounds.insetBy(dx: -0.5, dy: -0.5)
            check(wheel.dots.count == 7 && wheel.dots.allSatisfy { wheelBounds.contains($0.frame) }
                    && wheel.debugNameRects.allSatisfy { wheelBounds.contains($0) },
                  "\(Int(scale))x: every dot and every name is inside the wheel", &ok)
            check(card.mergeStrip.debugRisk == "Risk, by the crewmate: Sensitivity high \u{00B7} Behavior, Undo and "
                    + "Novelty medium \u{00B7} the rest low",
                  "\(Int(scale))x: the risk line, by the crewmate: \(card.mergeStrip.debugRisk)", &ok)
            let surface = HelmTheme.nsColor(ThemeManager.shared.theme.chromeBackgroundHex)
            if let word = instruments.debugPoseWordColor {
                check(HelmContrast.ratio(word, surface) >= 4.5,
                      "\(Int(scale))x: the Log Pose's word is legible in its tint: "
                        + "\(String(format: "%.2f", HelmContrast.ratio(word, surface)))", &ok)
            }
            check(card.mergeStory.checkedFold.debugText == "Three suites."
                    && card.mergeStory.notDoneFold.debugText == "The live merge.",
                  "\(Int(scale))x: both folds open", &ok)
            // Closed and opened again, a fold's words still wrap at its width.
            let fold = card.mergeStory.checkedFold
            fold.button.performClick(nil)
            harness.settle()
            check(fold.debugText.isEmpty, "\(Int(scale))x: a second click closes the fold", &ok)
            let closedInk = inkStart(of: fold.button).map { fold.button.frame.minX + $0 }
            fold.button.performClick(nil)
            harness.settle()
            let openInk = inkStart(of: fold.button).map { fold.button.frame.minX + $0 }
            let words = fold.debugTextFrame
            check(fold.debugText == "Three suites." && abs(words.width - fold.bounds.width) <= 0.5 && words.minX >= -0.5,
                  "\(Int(scale))x: opened again, its words fill its width: \(words.width) of \(fold.bounds.width)", &ok)
            // The chevron's painted ink on the words' edge, open or closed. A
            // quiet button pads its glyph about 10pt in, and the fold sits it
            // back by that much. What is left is the symbol's own bearing.
            if let closedInk, let openInk {
                let closedGap = closedInk - words.minX
                let openGap = openInk - words.minX
                check(closedGap >= -0.5 && closedGap <= 2.5 && openGap >= -0.5 && openGap <= 2.5,
                      "\(Int(scale))x: the fold's chevron sits on its words' edge: \(closedGap)pt closed, "
                        + "\(openGap)pt open", &ok)
                check(abs(closedInk - openInk) <= 1,
                      "\(Int(scale))x: the chevron stays put when the fold opens: \(closedInk) then \(openInk)", &ok)
            } else {
                fail("\(Int(scale))x: the fold's button painted no ink, so the chevron check would be vacuous", &ok)
            }
            // The page's widths, a half point among them (AGENTS.md): the
            // card's story, instruments and strip never hold the window.
            let pixel = 1 / harness.window.backingScaleFactor
            for width: CGFloat in [800, 960, 1280, 1512.5, 1800] {
                harness.window.setContentSize(NSSize(width: width, height: 1100))
                harness.settle()
                let content = harness.window.contentView?.frame.size ?? .zero
                check(abs(content.width - width) <= pixel && abs(content.height - 1100) <= pixel,
                      "\(Int(scale))x: with a merge card open, at \(width)pt the window keeps its size: \(content)", &ok)
                let story = frame(card.mergeStory, in: card)
                let strip = frame(card.mergeStrip, in: card)
                let inner = card.bounds.insetBy(dx: HelmMetrics.s2, dy: 0)
                check(story.minX >= inner.minX && story.maxX <= inner.maxX && strip.maxX <= inner.maxX
                        && card.mergeStrip.row.frame.width <= card.mergeStrip.bounds.width + 0.5,
                      "\(Int(scale))x: at \(width)pt the story and the strip keep inside the card: "
                        + "\(story.minX)-\(story.maxX), \(strip.maxX) in \(card.bounds.width)", &ok)
            }
            harness.window.setContentSize(NSSize(width: 1280, height: 1100))
            harness.settle()
            let narrow = VegapunkRiskInstruments.plan(width: 300, pose: instruments.pose.intrinsicContentSize,
                                                      wheel: wheel.intrinsicContentSize, undoCaption: NSSize(width: 40, height: 16),
                                                      poseWord: NSSize(width: 90, height: 17),
                                                      wheelCaption: NSSize(width: 200, height: 16), noteHeight: 30)
            check(!narrow.sideBySide && narrow.wheel.minY > narrow.pose.maxY && narrow.note.minY > narrow.wheel.maxY,
                  "\(Int(scale))x: narrower than both, they stack, with the note under them", &ok)
        }
    }

    private static func checkTheInstrumentNotes(_ ok: inout Bool) {
        print("\n-- a note on rest, kept by a click, closed by Escape --")
        guard let harness = mergeHarness(risk: VegapunkCardSelfTest.fullRisk, &ok) else { return }
        defer { harness.close() }
        let card = harness.card
        answerRead(harness, prReply("SUCCESS"))
        let instruments = card.mergeStory.instruments
        let rest = VegapunkRiskInstruments.restWords(instruments.wheel.risk)
        check(instruments.noteText == rest, "at rest the line says how to read the notes: \(instruments.noteText)", &ok)
        guard let dot = instruments.wheel.dots.first(where: { $0.dimension == .sensitivity }) else {
            fail("no dot for Sensitivity", &ok)
            return
        }
        let event = NSEvent.enterExitEvent(with: .mouseEntered, location: .zero, modifierFlags: [], timestamp: 0,
                                           windowNumber: harness.window.windowNumber, context: nil, eventNumber: 0,
                                           trackingNumber: 0, userData: nil)
        if let event {
            dot.mouseEntered(with: event)
            check(instruments.noteText == "Sensitivity \u{00B7} sign-ins, keys, payments or a release\nIt adds a sign-in.",
                  "resting on a dot shows its note: \(instruments.noteText)", &ok)
            dot.mouseExited(with: event)
            check(instruments.noteText == rest, "and leaving it puts the line back", &ok)
        }
        dot.scrollToVisible(dot.bounds)
        harness.settle()
        guard harness.window.contentView?.hitTest(harness.window.contentView?.convert(
                dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil), from: nil) ?? .zero) === dot
        else {
            fail("fixture: a click at the dot's centre would not land on the dot", &ok)
            return
        }
        // Ordered in (and still off every display), so the window server
        // delivers the click as it does a real one.
        harness.window.orderFront(nil)
        harness.settle()
        let point = dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let click = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                              timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: harness.window.windowNumber, context: nil, eventNumber: 0,
                                              clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                harness.window.sendEvent(click)
            }
        }

        harness.settle()
        check(instruments.pinned == "sensitivity" && instruments.noteText.hasPrefix("Sensitivity")
                && card.ownsFocus,
              "a real click keeps the note open and gives the card the keys: \(instruments.noteText) "
                + "(key window \(harness.window.isKeyWindow))", &ok)
        check(merges(harness).isEmpty, "a click on the wheel merges nothing", &ok)
        harness.key(53, "\u{1b}")
        check(instruments.pinned == nil && instruments.noteText == rest, "Escape closes it", &ok)
        check(instruments.pose.accessibilityPerformPress() && instruments.pinned == "pose"
                && instruments.noteText.hasPrefix("Undo \u{00B7} needs a step"),
              "VoiceOver's press on the Log Pose keeps its note open: \(instruments.noteText)", &ok)
        check(dot.accessibilityLabel() == "Sensitivity \u{00B7} sign-ins, keys, payments or a release, high. "
                + "It adds a sign-in." && dot.accessibilityRole() == .button,
              "each dot is a button VoiceOver reads whole", &ok)
    }
}


// MARK: - The sea, in this suite's window
//
// Vegapunk, Phase 2: the sea's window half, run from
// `VegapunkCardViewSelfTest.checkTheSea`, in the harness that already owns
// the page in an off-screen window. So it adds no window-backed suite
// (`NEEDS_SESSION` is at its ceiling), and it is not a file of its own:
// `Phase3PolishSelfTest` allows only five more files in `SelfTests/` than
// `FM_RUN_` flags, and that slack is used up. The headless half is
// `VegapunkSceneSelfTest`.
//
// What it pins:
//
//  1. **Frames at the runner's scale**, at 1x and at 2x: the sea in its
//     slot, 0.65 of its width tall between 300 and 440 points, the island
//     centred, and the window holding its width from the page's floor to a
//     wide screen. Every comparison allows one device pixel at the window's
//     own scale, because CI's runner is 1x and a dev Mac is 2x.
//  2. **The pointer and the keys**, through the scene's own event methods
//     and real events: a click on a ship pins its card and takes the keys, a
//     click on the card keeps it, Escape lets it go, a click on open sea
//     lets it go, the pointer on a ship stops the ships and shows the card,
//     the pointer on the card keeps it, and a row picked in the list lights
//     its ship.
//  3. **Pause motion**, through its real toolbar button: the sea holds
//     still, the button says Resume motion, and the choice outlives the
//     page.
//  4. **On screen only (GL-13)**: the page sets the sea moving when its
//     window is on screen and holds it still when the window is covered,
//     the page is hidden or the app locks. Low Power Mode, through the
//     motion gate's own notification, holds it still too.

@MainActor
enum VegapunkSceneWindowChecks {

    static func run() -> Bool {
        let savedReduced = HelmMotion.reducedOverrideForTests
        let savedPaused = AppSettings.shared.vegapunkMotionPaused
        defer {
            HelmMotion.reducedOverrideForTests = savedReduced
            AppSettings.shared.vegapunkMotionPaused = savedPaused
            DecorativeMotionGate.resetOverridesForTests()
        }
        var ok = true
        let cases: [(inout Bool) -> Void] = [checkTheFramesAtTheRunnersScale, checkThePointerAndTheKeys,
                                             checkPauseMotion, checkOnScreenOnly]
        for each in cases {
            HelmMotion.reducedOverrideForTests = false
            AppSettings.shared.vegapunkMotionPaused = false
            DecorativeMotionGate.resetOverridesForTests()
            var caseOK = true
            autoreleasepool { each(&caseOK) }
            ok = ok && caseOK
        }
        return ok
    }

    private typealias Harness = VegapunkCardViewSelfTest.Harness

    private static let phase0 = VegapunkSceneSelfTest.phase0
    private static let lockFix = VegapunkSceneSelfTest.lockFix

    private static func node(_ scene: VegapunkSceneView, _ id: String) -> VegapunkShipNode? {
        scene.nodes.first { $0.id == id }
    }

    /// A ship's middle, in the window.
    private static func point(of id: String, in scene: VegapunkSceneView) -> NSPoint? {
        guard let frame = node(scene, id)?.drawnFrame else { return nil }
        return scene.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
    }

    private static func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
    }

    /// Puts the page's window on screen, or takes it off, and posts the real
    /// occlusion notification the page listens for.
    private static func onScreen(_ visible: Bool, _ harness: Harness) {
        harness.page.debugWindowOnScreen = visible
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: harness.window)
    }

    /// Answers every read the page started since `from`, so none is left
    /// waiting on its watchdog.
    private static func answerReads(_ harness: Harness, from first: Int) {
        let count = harness.snapshots.invocations.count
        guard count > first else { return }
        for index in first..<count {
            harness.snapshots.complete(index, with: VegapunkSnapshotSelfTest.exited(VegapunkSnapshotSelfTest.fullJSON))
        }
        VegapunkSnapshotSelfTest.spin { !harness.source.isReading }
        harness.settle()
    }

    private static func moving(_ scene: VegapunkSceneView) -> Bool {
        scene.loopsAllowed && node(scene, phase0)?.isSailing == true
            && VegapunkSceneSelfTest.animations(in: scene) > 0
    }

    private static func still(_ scene: VegapunkSceneView) -> Bool {
        !scene.loopsAllowed && VegapunkSceneSelfTest.animations(in: scene) == 0
    }

    // MARK: 1 - frames

    private static func checkTheFramesAtTheRunnersScale(_ ok: inout Bool) {
        for scale: CGFloat in [1, 2] {
            print("\n-- the sea's frames at \(Int(scale))x --")
            let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, backingScale: scale)
            defer { harness.close() }
            let page = harness.page, scene = page.debugScene, window = harness.window
            let pixel = 1 / window.backingScaleFactor
            check(window.backingScaleFactor == scale, "fixture: the window lays out at \(window.backingScaleFactor)x",
                  &ok)
            check(!page.sceneSlot.isHidden && scene.window === window && scene.nodes.count == 4,
                  "a read draws the sea in the page", &ok)
            for width: CGFloat in [660, 1000, 1280, 1800] {
                window.setContentSize(NSSize(width: width, height: 1100))
                harness.settle()
                scene.layoutSubtreeIfNeeded()
                let frame = scene.frame
                let expected = min(VegapunkSceneView.maximumHeight,
                                   max(VegapunkSceneView.minimumHeight, frame.width * VegapunkSceneView.aspect))
                let content = window.contentView?.frame.width ?? 0
                print("  at \(Int(width))pt: the sea is \(frame.width) x \(frame.height)")
                check(abs(content - width) <= pixel,
                      "at \(width)pt the window keeps its width: \(content)", &ok)
                check(frame.width > 0 && abs(frame.width - page.sceneSlot.frame.width) <= pixel
                        && abs(frame.height - expected) <= pixel,
                      "at \(width)pt the sea is \(frame.size), expected \(expected) tall", &ok)
                guard let geometry = scene.geometry else {
                    fail("at \(width)pt the sea never laid out", &ok)
                    continue
                }
                let island = scene.island.drawnFrame
                check(abs(island.midX - scene.bounds.midX) <= pixel
                        && geometry.orbitWidth <= scene.bounds.width + pixel
                        && scene.nodes.allSatisfy { scene.bounds.insetBy(dx: -pixel, dy: -pixel).contains($0.drawnFrame) },
                      "at \(width)pt the island is centred and every ship is inside the sea", &ok)
                scene.pin(lockFix)
                harness.settle()
                let card = scene.card.frame
                check(!scene.card.isHidden && scene.bounds.insetBy(dx: -pixel, dy: -pixel).contains(card)
                        && scene.card.docked == VegapunkHoverCard.docks(inSea: frame.width)
                        && card.height <= scene.bounds.height - 2 * VegapunkHoverCard.inset + pixel,
                      "at \(width)pt the pinned card \(card) sits inside the sea, docked only when narrow", &ok)
                if let ship = node(scene, lockFix)?.drawnFrame, !scene.card.docked {
                    check(!card.intersects(ship), "at \(width)pt the card is clear of its ship", &ok)
                }
                scene.pin(nil)
            }
        }
    }

    // MARK: 2 - pointer and keys

    private static func checkThePointerAndTheKeys(_ ok: inout Bool) {
        print("\n-- the pointer and the keys: pin, keep, let go, hover, a row lights its ship --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, backingScale: 1)
        defer { harness.close() }
        let scene = harness.page.debugScene, window = harness.window
        scene.scrollToVisible(scene.bounds)
        harness.settle()
        // AppKit calls this on a window's display pass, which a probe window
        // never runs, so the check makes the same call.
        scene.updateTrackingAreas()
        check(scene.trackingAreas.contains { $0.owner === scene && $0.options.contains(.mouseMoved)
                && $0.options.contains(.mouseEnteredAndExited) && $0.options.contains(.inVisibleRect) },
              "the sea watches the pointer move, enter and leave", &ok)
        guard let ship = point(of: lockFix, in: scene) else {
            fail("the call's ship is not drawn", &ok)
            return
        }

        let hit = ConnectionsCardsSelfTest.realClick(at: ship, in: window)
        check(hit === scene, "a click on a ship reaches the sea: \(String(describing: hit))", &ok)
        check(scene.pinnedID == lockFix && scene.card.debugTaskID == "grandline-lock-fix"
                && window.firstResponder === scene,
              "a click on a ship pins its card and takes the keys", &ok)
        let onCard = scene.convert(NSPoint(x: scene.card.frame.midX, y: scene.card.frame.midY), to: nil)
        _ = ConnectionsCardsSelfTest.realClick(at: onCard, in: window)
        check(scene.pinnedID == lockFix && !scene.card.isHidden, "a click on the card keeps it", &ok)
        window.sendEvent(VegapunkCardViewSelfTest.keyEvent(53, "\u{1B}", in: window))
        check(scene.pinnedID == nil && scene.card.isHidden && window.firstResponder !== scene,
              "Escape lets it go, and gives the keys back", &ok)

        _ = ConnectionsCardsSelfTest.realClick(at: ship, in: window)
        let open = scene.convert(NSPoint(x: 4, y: 4), to: nil)
        check(scene.shipID(at: NSPoint(x: 4, y: 4)) == nil, "fixture: the sea's corner is open water", &ok)
        _ = ConnectionsCardsSelfTest.realClick(at: open, in: window)
        check(scene.pinnedID == nil && scene.card.isHidden, "a click on open sea lets a pinned card go", &ok)
        _ = ConnectionsCardsSelfTest.realClick(at: ship, in: window)
        _ = ConnectionsCardsSelfTest.realClick(at: ship, in: window)
        check(scene.pinnedID == nil, "a second click on the pinned ship lets it go", &ok)

        // The pointer: the sea's own handlers, which its tracking area
        // calls, with real events.
        scene.setActive(true)
        check(moving(scene), "on screen, the ships sail", &ok)
        if let moved = mouse(.mouseMoved, at: ship, in: window) { scene.mouseMoved(with: moved) }
        check(scene.hoveredID == lockFix && scene.card.debugTaskID == "grandline-lock-fix" && !scene.shipsSail
                && node(scene, phase0)?.isSailing == false && scene.loopsAllowed,
              "the pointer on a ship stops the ships, shows its card, and the loops run on", &ok)
        let cardPoint = scene.convert(NSPoint(x: scene.card.frame.midX, y: scene.card.frame.midY), to: nil)
        if let moved = mouse(.mouseMoved, at: cardPoint, in: window) { scene.mouseMoved(with: moved) }
        check(scene.hoveredID == lockFix && !scene.card.isHidden, "the pointer on the card keeps it", &ok)
        if let moved = mouse(.mouseMoved, at: open, in: window) { scene.mouseMoved(with: moved) }
        check(scene.hoveredID == nil && scene.card.isHidden && node(scene, phase0)?.isSailing == true,
              "the pointer on open sea lets it go, and the ships sail on", &ok)
        if let entered = mouse(.mouseMoved, at: ship, in: window) { scene.mouseEntered(with: entered) }
        if let exited = mouse(.mouseMoved, at: open, in: window) { scene.mouseExited(with: exited) }
        check(scene.hoveredID == nil && scene.card.isHidden, "the pointer leaving the sea lets it go", &ok)
        scene.setActive(false)

        check(harness.press(row: phase0) && scene.litID == phase0 && node(scene, phase0)?.isLit == true
                && scene.nodes.filter(\.isLit).count == 1,
              "a row picked in the list lights its ship", &ok)
    }

    // MARK: 3 - Pause motion

    private static func checkPauseMotion(_ ok: inout Bool) {
        print("\n-- Pause motion, through its toolbar button --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, backingScale: 1)
        defer { harness.close() }
        let page = harness.page, scene = page.debugScene, button = page.debugMotionButton
        let reads = harness.snapshots.invocations.count
        onScreen(true, harness)
        answerReads(harness, from: reads)
        check(scene.isActive && moving(scene), "on screen, the sea moves", &ok)
        check(button.title == "Pause motion" && button.accessibilityLabel() == "Pause motion",
              "the button offers Pause motion", &ok)
        button.performClick(nil)
        check(AppSettings.shared.vegapunkMotionPaused && scene.motionPaused && still(scene)
                && scene.nodes.allSatisfy { !$0.isSailing },
              "a press holds every ship, light and loop still, and is kept", &ok)
        check(button.title == "Resume motion" && button.accessibilityLabel() == "Resume motion",
              "and the button offers Resume motion", &ok)
        let home = harness.home
        let again = VegapunkController(source: VegapunkSnapshotSource(home: { home },
                                                                      runner: VegapunkSnapshotSelfTest.HeldRunner().run,
                                                                      timing: VegapunkSnapshotSelfTest.quick),
                                       drafts: VegapunkDraftStore(directory: harness.draftsFolder))
        _ = again.view
        check(again.debugScene.motionPaused && again.debugMotionButton.title == "Resume motion",
              "a page built later is still paused", &ok)
        button.performClick(nil)
        check(!AppSettings.shared.vegapunkMotionPaused && !scene.motionPaused && moving(scene)
                && button.title == "Pause motion",
              "a second press lets it move again", &ok)
        onScreen(false, harness)
    }

    // MARK: 4 - on screen only

    private static func checkOnScreenOnly(_ ok: inout Bool) {
        print("\n-- on screen only (GL-13), and Low Power Mode --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, backingScale: 1)
        defer { harness.close() }
        let page = harness.page, scene = page.debugScene
        check(!scene.isActive && still(scene), "a page whose window is not on screen holds still", &ok)
        var reads = harness.snapshots.invocations.count
        onScreen(true, harness)
        answerReads(harness, from: reads)
        check(scene.isActive && moving(scene) && scene.debugGate?.isAttached == true,
              "on screen, it moves and the gate watches", &ok)

        DecorativeMotionGate.lowPowerOverrideForTests = true
        NotificationCenter.default.post(name: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil)
        VegapunkSnapshotSelfTest.spin { !scene.loopsAllowed }
        check(still(scene), "Low Power Mode holds it still", &ok)
        DecorativeMotionGate.lowPowerOverrideForTests = false
        NotificationCenter.default.post(name: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil)
        VegapunkSnapshotSelfTest.spin { scene.loopsAllowed }
        check(moving(scene), "and it moves again when Low Power Mode is off", &ok)

        onScreen(false, harness)
        check(!scene.isActive && still(scene) && scene.debugGate?.isAttached == false,
              "a covered window holds it still and the gate stops watching", &ok)
        reads = harness.snapshots.invocations.count
        onScreen(true, harness)
        answerReads(harness, from: reads)
        AppLockGate.shared.setLocked(true)
        check(!scene.isActive && still(scene), "the app locking holds it still", &ok)
        reads = harness.snapshots.invocations.count
        AppLockGate.shared.setLocked(false)
        answerReads(harness, from: reads)
        check(scene.isActive && moving(scene), "and unlocking lets it move", &ok)
        page.viewWillDisappear()
        page.viewDidDisappear()
        check(!scene.isActive && still(scene), "a hidden page holds it still", &ok)
        reads = harness.snapshots.invocations.count
        page.viewWillAppear()
        answerReads(harness, from: reads)
        check(scene.isActive && moving(scene), "and shown again it moves", &ok)
        onScreen(false, harness)
    }
}

#endif
