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
                     checkTheBoxRecords] {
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
            for path in [VegapunkActions.holdScriptPath, VegapunkInboxLine.scriptPath] {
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
            let actions = VegapunkActions(home: { home }, runner: writes.run, temporaryDirectory: answers,
                                          today: { day })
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
