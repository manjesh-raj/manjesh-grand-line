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
//  1. **The card**, as drawn, opened over the sea: the study's header (the
//     DECISION chip, the task id and the model chip) and its poster line,
//     the headline, the body, the reply and the day, the study's buttons
//     (Save and defer, Abandon, Critique, Approve) with their keys and Chat
//     after them, the exact commands, and the read-only facts under it. With
//     the setting off, a notice says so and opens Settings, and the buttons
//     that answer are off. Critique only files a note, so it stays on.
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
//  5. **Save and defer**: a held work item releases on Approve, the day
//     picked is the day sent, and a day that is not after today is refused
//     before anything runs.
//  6. **The lock refuses** a key and a click alike, with nothing run.
//  7. **An attention and a note**: reading the state again, opening Crew,
//     and Got it closing the card for good. Then **Chat, Critique and
//     Abandon**: Chat opens the thread, Critique files a note asking for an
//     independent review and keeps the call open, and Abandon answers in
//     words that drop the call, without releasing a held work item.
//  8. **A draft survives a relaunch**, and is never laid over a different
//     question.
//  9. **The sea's window half** (Phase 2), in this suite's own window:
//     `VegapunkSceneWindowChecks` has the list.
// 10. **The line (Phase 3)**: the message box floating at the foot of the
//     page, capped and centred at 1x and 2x, inside the fixed band the sea
//     keeps clear, its rounds scrolling rather than growing the window and
//     the band growing with them; I from the page and never from an open
//     card, Return sending through the recording runner with the words on
//     stdin, Escape back to the page; a failure keeping the words and the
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
// 12. **The preview (Phase 5)**: "No preview declared" on a decision with
//     none and no section on any other card, with no web view anywhere;
//     an unknown pointer never built, though a real page is at its path; a
//     declared page built only while the page can be seen, served once,
//     its inline script run once, kept through a refresh, and torn down when
//     the window is covered, the app locks, the page hides or the card
//     changes; a hostile page that reaches a loopback listener and runs a
//     `file://` script when opened plainly, and reaches nothing in the card:
//     no request, no disk, no navigation, no window, no WebRTC, no
//     clipboard, no storage and no bridge; keys pressed in it never reaching
//     the card's answer, its reply or its thread, nor the message box, with
//     answering on, and Escape giving the keys back; a page over the cap
//     offered in Finder and never loaded; and the section's layout at 1x
//     and 2x, at the page's floor, with the window never growing.
// 13. **The first mate's replies as cards**: a question opening by itself
//     with an answer field, answered on the note path, and a note with Got
//     it. The box keeps only what is still open: a first launch shows none
//     of an earlier session's replies, Got it and an answer take a reply out
//     of the box and keep it as seen at once, Escape leaves it there, and a
//     quit with the page open leaves the next launch with nothing old. A
//     reply marked `Question:` with no question mark opens as a question,
//     and its answer quotes it.
// 14. **Three bugs of the 2026-12-23 review, each as the state between two
//     events**: a crew answer sent once when its card is left and opened
//     again mid-send (FA-B-03), a reworded question keeping the words typed
//     for it, open or away (FA-B-04), and a thread follow-up typed while its
//     note was on the way surviving a move to another card (FA-B-06).
// 15. **A read that changes nothing draws nothing (FA-PF-01)**: an unchanged
//     read neither draws the page again nor builds a date formatter, and a
//     read that changes one row keeps every other row's view, and the
//     keyboard on the row that had it, in the same list and in the other
//     card's.
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit
import WebKit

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
                     checkAnAttentionAndANote, checkCritiqueAbandonAndChat, checkADraftSurvivesARelaunch, checkTheSea,
                     checkTheBoxAndItsKeys, checkANoteThatFails, checkTheThread, checkTheBoxLayout,
                     checkTheBoxRecords, checkTheMergeCardDrawn, checkNotDeclaredIsPainted,
                     checkMergeWaitsForGreen, checkNoKeyMerges, checkOneClickMergesOnce, checkAMergeThatIsRefused,
                     checkTheMergeCardLayout, checkTheInstrumentNotes, checkNoPreviewDeclared,
                     checkAnUnknownPreviewNeverLoads, checkAPreviewPlaysWhileSeen, checkAHostilePreviewReachesNothing,
                     checkKeysInThePreviewAreThePages, checkAPreviewOverTheCap, checkThePreviewLayout,
                     checkTheReplyCard, checkWhenAReplyWaits, checkTheBoxKeepsOnlyWhatIsOpen,
                     checkAMarkedQuestion, checkAnsweringACrewQuestion, checkACrewSendNobodyConfirmed,
                     checkWalkingTheWaitingCards, checkChipsOnTheCard, checkTheHeaderMenu, checkALongBodyFolds,
                     checkTheDetailsRows, checkCodeAndATaskOnTheCard, checkAChipBelowTheFold,
                     checkACrewAnswerIsSentOnce, checkARewordedQuestionKeepsTheWords,
                     checkAFollowUpTypedDuringASendIsKept, checkAReadThatChangesNothingDrawsNothing,
                     checkWhatVoiceOverHears] {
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
        /// The inbox reader, so a case can land a newer reading.
        let line: VegapunkInboxLine
        let source: VegapunkSnapshotSource
        let actions: VegapunkActions
        let page: VegapunkController
        let window: NSWindow
        var crewOpened = 0
        var crewOpenedWith: (taskID: String?, key: String?)?
        var settingsOpened = 0
        private let ownsDrafts: Bool

        /// Stands for the harness's own home in `json` and in `files`, so a
        /// reading can name a file the harness writes.
        static let homeToken = "@HOME@"
        /// The reading the page was given, with `homeToken` filled in.
        let reading: String

        /// `backingScale` lays the window out at that scale, not the screen's
        /// (`OffScreenProbeWindow.swift`, "runner's scale"). `files` are
        /// written under the home before the page reads, keyed by their path
        /// in it. The page opens on the sea with no card open; with
        /// `opensFirstCall` the harness then picks the desk's first row on
        /// the Decisions card, as the captain would, so a case starts on
        /// that call's card. `deskCursor` is the reply cursor the page kept
        /// from an earlier launch: by default the one before any reply, so
        /// every reply in a case's receipts is this session's. Nil is a
        /// first launch, whose desk kept none (`VegapunkInboxLine`, "The
        /// session").
        init(json: String, draftsFolder: URL? = nil, backingScale: CGFloat? = nil,
             receipts: String = VegapunkCardViewSelfTest.quietReceipts, files: [String: Data] = [:],
             opensFirstCall: Bool = true, deskCursor: String? = VegapunkInboxLine.noReplyCursor) {
            let home = VegapunkSnapshotSelfTest.makeHome(script: VegapunkSnapshotSelfTest.successScript)
            // The real path, as `realpath(3)` gives it, so a page's own
            // `file://` links name what the preview reader resolves.
            let root = VegapunkPreview.resolved(home.path) ?? home.path
            for (path, data) in files {
                let text = String(data: data, encoding: .utf8)
                let filled = text.map { Data($0.replacingOccurrences(of: Self.homeToken, with: root).utf8) } ?? data
                VegapunkCardSelfTest.put(home, path, filled)
            }
            let reading = json.replacingOccurrences(of: Self.homeToken, with: root)
            self.reading = reading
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
            self.actions = actions
            let desk = VegapunkDeskStore(directory: drafts)
            if let deskCursor { desk.setReplyCursor(deskCursor) }
            let line = VegapunkInboxLine(home: { home }, runner: lines.run, timing: VegapunkLineSelfTest.quick,
                                         desk: desk)
            self.line = line
            let engine = VegapunkLineSelfTest.FakeBoxEngine()
            boxEngine = engine
            let dictation = VegapunkLineDictation(engine: { engine })
            page = VegapunkController(source: source, actions: actions,
                                      drafts: VegapunkDraftStore(directory: drafts), line: line,
                                      dictation: dictation)
            window = OffScreenProbe.window(width: 1280, height: 1100, backingScale: backingScale)
            window.contentViewController = page
            // The page's one clock, which the card and Details both read.
            page.clock = { day }
            page.onOpenCrew = { [unowned self] taskID, key in
                self.crewOpened += 1
                self.crewOpenedWith = (taskID, key)
            }
            page.onOpenSettings = { [unowned self] in self.settingsOpened += 1 }
            page.viewWillAppear()
            page.debugRefreshButton.performClick(nil)
            snapshots.complete(0, with: VegapunkSnapshotSelfTest.exited(reading))
            VegapunkSnapshotSelfTest.spin { self.page.debugDesk.status == .shown }
            settle()
            if opensFirstCall, let first = page.debugDesk.defaultSelection { _ = press(row: first) }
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

        /// The keyboard's way to a row: open the rail's card that lists it,
        /// then focus the row's press surface and send a real Return. (A row
        /// presses through a click recognizer, which a direct `mouseDown`
        /// never reaches.)
        func press(row id: String) -> Bool {
            guard let holder = page.debugRail.cards.first(where: { $0.queue.debugRow(id) != nil }),
                  open(holder), let row = holder.queue.debugRow(id),
                  let surface = VegapunkCardViewSelfTest.firstSubview(of: HoverHighlightView.self, in: row),
                  window.makeFirstResponder(surface) else { return false }
            window.sendEvent(VegapunkCardViewSelfTest.keyEvent(36, "\r", in: window))
            settle()
            return page.debugSelectedID == id
        }

        /// Opens a card of the rail as the keyboard does: its header, then
        /// a real Return.
        @discardableResult
        func open(_ card: VegapunkRailCard) -> Bool {
            if card.isOpen { return true }
            guard window.makeFirstResponder(card.header) else { return false }
            window.sendEvent(VegapunkCardViewSelfTest.keyEvent(36, "\r", in: window))
            settle()
            return card.isOpen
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
        card.commandBox.debugLines.filter { !$0.command.isEmpty }.map { "\($0.key) \($0.command)" }
    }

    // MARK: 1 - the card

    private static func checkTheCard(_ ok: inout Bool) {
        print("\n-- the card, as drawn --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card
        check(harness.page.debugSelectedID == "hold:\(palette)" && !card.isHidden && harness.page.debugPopover.isOpen,
              "the first call's card opens over the sea", &ok)
        // C10: the poster says how long ago the call was asked, against the
        // page's clock, and its tooltip the whole time. The age itself is
        // `VegapunkCardSelfTest`'s, on fixed instants: here the time zone
        // moves it, so only its shape is pinned.
        check(card.debugStamp == "DECISION" && card.debugThemedLine.hasPrefix("CAPTAIN\u{2019}S CALL \u{00B7} ASKED ")
                && card.debugThemedLine.hasSuffix(" AGO") && card.debugPosterTooltip?.hasPrefix("Asked ") == true
                && card.debugStampDetail == "\(palette) \u{00B7} FIRSTMATE",
              "the study's header: the DECISION chip, the ask's age, the task id, and the model chip (firstmate, "
                + "with no model read): \(card.debugStamp), \(card.debugThemedLine), \(card.debugStampDetail)", &ok)
        check(card.debugHeadline == "Pick the palette for the lock screen" && card.debugBody == reason
                && card.debugYouAsked.isEmpty,
              "the headline and the reason, and no You asked without a brief", &ok)
        check(card.debugReplyShown && card.debugPutAsideShown && card.debugReplyCaption == "Your answer, in words",
              "a reply field and a day to put it aside until", &ok)
        // FA-UI-06 of the 2026-12-23 review: the row read ⌘4 ⌘3 ⌘2 ⌘1 left
        // to right, and two of the four commands were the same line. The
        // keys are a list now, ⌘1 first, each a sentence naming its button.
        check(card.debugButtonTitles == ["Save and defer", "Abandon", "Critique", "Approve"]
                && card.debugKeys == ["", "", "", ""] && card.debugChatShown,
              "FA-UI-06: the study's buttons with no numbered keys in the row, then Chat: "
                + "\(card.debugButtonTitles) \(card.debugKeys)", &ok)
        check(card.commandBox.debugWellText == "\u{2318}1\tApprove records your answer and closes this call.\n"
                + "\u{2318}2\tCritique asks the first mate for an independent review. The call stays open.\n"
                + "\u{2318}3\tAbandon closes the call as dropped.\n"
                + "\u{2318}4\tSave and defer puts the call aside until the day you pick.",
              "FA-UI-06: the box says what each key's button does, \u{2318}1 first: \(card.commandBox.debugWellText)", &ok)
        check(card.debugClosing.isEmpty,
              "FA-UI-06: the closing line no longer repeats \u{2318}1's sentence: \(card.debugClosing)", &ok)
        check(card.commandBox.debugShownScript.isEmpty && !card.commandBox.commandsToggle.isHidden
                && card.commandBox.commandsToggle.title == VegapunkCommandBox.showWords,
              "FA-UI-06: the script lines wait behind Show the commands", &ok)
        card.commandBox.commandsToggle.performClick(nil)
        let shownScript = card.commandBox.debugShownScript
        check(shownScript.contains("fm-captain-hold.sh answer \(palette) --decision-file <your answer>")
                && shownScript.contains("--decision-file \(VegapunkActions.abandonFilePlaceholder)")
                && card.commandBox.commandsToggle.title == VegapunkCommandBox.hideWords,
              "FA-UI-06: a click shows the commands, and Abandon's says the file it writes: \(shownScript)", &ok)
        card.commandBox.commandsToggle.performClick(nil)
        check(card.commandBox.debugShownScript.isEmpty, "FA-UI-06: a second click hides them again", &ok)
        checkTheFooter(card, "with room", &ok)
        checkTheFooterWrapsAtTheFloor(harness, "at the floor", countLine: false, &ok)
        var commands = ["\u{2318}1 fm-captain-hold.sh answer \(palette) --decision-file <your answer>"]
        commands.append("\u{2318}2 fm-inbox.sh note --request-id <new> --json -")
        commands.append("\u{2318}3 fm-captain-hold.sh answer \(palette) --decision-file "
                        + VegapunkActions.abandonFilePlaceholder)
        commands.append("\u{2318}4 fm-captain-hold.sh hold \(palette) --reason \(VegapunkActions.reasonPlaceholder) "
                        + "--until 2026-12-18")
        check(lines(card) == commands, "the exact commands, before the click: \(lines(card))", &ok)
        check(card.commandBox.debugCaption == "Write your answer first." && card.commandBox.debugPreview.isEmpty,
              "nothing is said to be sent before there are words: \(card.commandBox.debugCaption)", &ok)
        check(harness.page.debugDetail.debugHeaderTitle == "Details"
                && harness.page.debugDetail.debugFacts.contains("Hold kind\tcaptain"),
              "the row's facts are under the card", &ok)

        check(harness.page.debugAnsweringNoticeShown && card.debugButtonsEnabled == [false, false, true, false]
                && card.debugHints.map(\.alphaValue) == [0.5, 0.5, 1, 0.5],
              "with the setting off, a notice says so and the write buttons and their keys are dimmed. Critique "
                + "writes a note, so it stays: \(card.debugButtonsEnabled)", &ok)
        harness.page.debugOpenSettingsButton.performClick(nil)
        check(harness.settingsOpened == 1, "the notice opens Settings", &ok)

        // FA-UX-13: each locked button says so with a lock, Critique (a
        // note) does not, and the notice is said once: Got it turns it into
        // a one-line chip with the same way to Settings, which stays.
        let symbols = card.buttons.map { $0.symbolName ?? "" }
        check(symbols == ["lock.fill", "lock.fill", "", "lock.fill"],
              "FA-UX-13: the three buttons answering gates carry a lock, Critique none: \(symbols)", &ok)
        let seenBefore = AppSettings.shared.vegapunkAnsweringNoticeSeen
        defer { AppSettings.shared.vegapunkAnsweringNoticeSeen = seenBefore }
        check(harness.page.debugAnsweringChip == nil && !seenBefore,
              "FA-UX-13: the fixture starts with the notice unseen and no chip", &ok)
        func buttons(in view: NSView) -> [HelmButton] {
            view.subviews.flatMap { ($0 as? HelmButton).map { [$0] } ?? buttons(in: $0) }
        }
        if let gotIt = buttons(in: harness.page.debugAnsweringNotice).first(where: { $0.title == "Got it" }) {
            gotIt.performClick(nil)
        } else {
            check(false, "FA-UX-13: the answering notice has no Got it", &ok)
        }
        check(!harness.page.debugAnsweringNoticeShown && harness.page.debugAnsweringChip != nil
                && AppSettings.shared.vegapunkAnsweringNoticeSeen,
              "FA-UX-13: Got it puts the notice away for good and leaves the one-line chip", &ok)
        harness.page.debugAnsweringChip?.performClick(nil)
        check(harness.settingsOpened == 2, "FA-UX-13: the chip opens Settings too", &ok)
        AppSettings.shared.vegapunkAnswersCalls = true
        check(!harness.page.debugAnsweringNoticeShown && harness.page.debugAnsweringChip == nil
                && card.debugButtonsEnabled == [true, true, true, true]
                && card.debugHints.map(\.alphaValue) == [1, 1, 1, 1]
                && card.buttons.allSatisfy { $0.symbolName == nil },
              "turning it on hides the notice and the chip, and wakes the buttons and drops their locks at once", &ok)
    }

    /// What each part of the footer needs, measured on fresh parts that no
    /// footer has placed: the count line, and each key and button, Chat's
    /// with them.
    private static func oneRowWidth(_ card: VegapunkCardView, countLine: Bool = true, _ ok: inout Bool) -> CGFloat {
        let footer = card.debugFooter
        let count = NSTextField(labelWithString: card.debugCount)
        count.font = HelmType.caption()
        var width = card.debugCount.isEmpty || !countLine ? 0 : count.fittingSize.width + HelmMetrics.s3
        for (index, (hint, button)) in zip(footer.hints, footer.buttons).enumerated() {
            // The copy carries the button's size and symbol too: FA-UX-13's
            // lock widens a button answering gates, and a copy without it
            // measured a row narrower than the footer's (CI failed on it,
            // at macOS 15's wider type, with room to spare locally).
            let fresh = HelmButton(title: button.title, variant: button.variant, size: button.size,
                                   symbol: button.symbolName)
            // Within a point: a button in a window rounds to its backing grid.
            check(abs(fresh.fittingSize.width - button.fittingSize.width) <= 1,
                  "fixture: the copy of \(button.title) measures as the button does: "
                    + "\(fresh.fittingSize.width) for \(button.fittingSize.width)", &ok)
            let key = HelmKeyHint(keys: hint.debugCapGlyphs)
            width += (hint.isHidden ? 0 : key.fittingSize.width + HelmMetrics.s1) + fresh.fittingSize.width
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
        let widestKey = footer.hints.filter { !$0.isHidden }.map(\.frame.width).max() ?? 0
        for (hint, button) in zip(footer.hints, footer.buttons) {
            let fresh = HelmKeyHint(keys: hint.debugCapGlyphs).fittingSize.width
            if !hint.isHidden {
                parts.append(("\(button.title)'s key", aligned(hint)))
                let gap = aligned(button).minX - aligned(hint).maxX
                let slot = stacked ? widestKey - hint.frame.width : 0
                check(abs(hint.frame.width - fresh) <= 1 && abs(gap - HelmMetrics.s1 - slot) <= 1,
                      "\(what): \(button.title)'s key sits \(HelmMetrics.s1)pt past its slot before it, at its own "
                        + "width: gap \(gap), width \(hint.frame.width) for \(fresh)", &ok)
            }
            parts.append((button.title, aligned(button)))
            let needs = HelmButton(title: button.title, variant: button.variant).fittingSize.width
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
        // The default ends the card's own buttons, and Chat, which opens the
        // thread rather than deciding, comes after it.
        let titles = footer.buttons.map(\.title)
        let defaultTitle = card.buttons.last?.title
        let chatLast = !card.debugChatShown || titles.last == VegapunkCardView.chatTitle
        let defaultPlace = card.debugChatShown ? titles.dropLast().last : titles.last
        check(chatLast && defaultPlace == defaultTitle,
              "\(what): the default is the last button that decides, then Chat: \(titles)", &ok)
    }

    /// One device pixel of `view`'s window: 0.5pt on a dev Mac, 1pt on a
    /// GitHub runner.
    private static func onePixel(_ view: NSView) -> CGFloat { 1 / (view.window?.backingScaleFactor ?? 1) }

    /// With room to spare, the footer is one row: the count line at the
    /// leading edge, the buttons at the trailing edge, each key beside its
    /// button. A count line the row has no room for takes a row of its own
    /// above the buttons, which stay one row.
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
        let needs = oneRowWidth(card, &ok)
        let buttonsNeed = oneRowWidth(card, countLine: false, &ok)
        guard footer.buttons.count >= 2, footer.bounds.width > buttonsNeed + 24 else {
            fail("\(what), fixture: the footer has no room to spare (\(footer.bounds.width) for \(buttonsNeed)), so "
                 + "a row that packs its parts and one that spreads them look the same", &ok)
            return
        }
        checkThePartsFit(card, what, &ok)
        let pixel = onePixel(footer)
        func aligned(_ view: NSView) -> NSRect { view.alignmentRect(forFrame: view.frame) }
        let oneRow = footer.bounds.width >= needs
        let parts = ((oneRow ? [footer.countLabel] : []) + footer.hints + footer.buttons).filter { !$0.isHidden }
        let centres = parts.map { aligned($0).midY }
        check((centres.max() ?? 0) - (centres.min() ?? 0) <= pixel + 0.01,
              "\(what), one row: every part is centred within a pixel (\(pixel)pt) of the others: \(centres)", &ok)
        check(footer.countLabel.isHidden || abs(aligned(footer.countLabel).minX) <= pixel / 2 + 0.01,
              "\(what): the count line leads: \(aligned(footer.countLabel).minX)", &ok)
        if !oneRow {
            let buttonsTop = footer.buttons.map(\.frame.minY).min() ?? 0
            check(!footer.countLabel.isHidden && footer.countLabel.frame.maxY <= buttonsTop,
                  "\(what): the count line takes a row of its own above the buttons: \(footer.countLabel.frame), "
                    + "buttons from \(buttonsTop)", &ok)
        }
        let trailing = aligned(footer.buttons.last ?? footer).maxX
        check(abs(trailing - footer.bounds.width) <= pixel / 2 + 0.01,
              "\(what): the last button ends at the trailing edge: \(trailing) in \(footer.bounds.width)", &ok)
    }

    /// At the page's floor the card is narrower than the footer's one row.
    /// The footer wraps rather than widening the card, so the window keeps
    /// its width: a count line takes a row of its own, then the buttons wrap
    /// into rows as the study's do, each row ending at the trailing edge, in
    /// order. Where every row holds one button, they share one width and
    /// their keys one column.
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
        let needs = oneRowWidth(card, &ok)
        // FA-UI-06 took the numbered keys out of the row, and with them the
        // width that made a held call's four buttons wrap at the page's
        // floor. The wrap still matters (a larger text size, a longer
        // title), so the footer is narrowed below its one row to try it.
        let buttonsRow = oneRowWidth(card, countLine: false, &ok)
        if footer.bounds.width >= buttonsRow, footer.buttons.count > 1 {
            check(footer.plan.oneRow || countLine,
                  "\(what): FA-UI-06, the buttons fit one row at the floor now the keys are in the box", &ok)
            // By frame and one pass of its own: an Auto Layout pass would
            // give it the card's width back.
            let narrow = (buttonsRow * 0.55).rounded()
            footer.setFrameSize(NSSize(width: narrow, height: footer.frame.height))
            footer.layout()
            footer.setFrameSize(NSSize(width: narrow, height: footer.plan.height))
        }
        guard footer.bounds.width > 0, footer.bounds.width < needs else {
            fail("\(what), fixture: the footer fits one row (\(footer.bounds.width) for \(needs)), so the wrap "
                 + "is never tried", &ok)
            return
        }
        // Measured against a pixel, never rounded to a whole point: see
        // `checkTheFooter`.
        let pixel = onePixel(footer)
        let buttons = footer.buttons
        // The rows, top to bottom: the buttons centred on one line.
        var rows: [[HelmButton]] = []
        for button in buttons {
            if let last = rows.last?.last, abs(last.frame.midY - button.frame.midY) <= pixel + 0.01 {
                rows[rows.count - 1].append(button)
            } else {
                rows.append([button])
            }
        }
        let stacked = rows.count == buttons.count
        checkThePartsFit(card, what, stacked: stacked, &ok)
        let buttonsTop = buttons.map(\.frame.minY).min() ?? 0
        if countLine {
            check(!footer.countLabel.isHidden && footer.countLabel.frame.maxY <= buttonsTop
                    && footer.countLabel.frame.minX < 0.5,
                  "\(what), the count line has a row of its own above the buttons: "
                    + "\(footer.countLabel.frame), buttons from \(buttonsTop)", &ok)
        } else {
            check(footer.countLabel.isHidden, "\(what), a card with nothing to count shows no count line", &ok)
        }
        let ends = rows.map { abs(($0.last?.frame.maxX ?? 0) - footer.bounds.width) <= pixel / 2 + 0.01 }
        let inOrder = zip(buttons, buttons.dropFirst()).allSatisfy { a, b in
            b.frame.minY >= a.frame.maxY - 0.5
                || (abs(a.frame.midY - b.frame.midY) <= pixel + 0.01 && b.frame.minX >= a.frame.maxX)
        }
        check(rows.count > 1 && ends.allSatisfy { $0 } && inOrder,
              "\(what), the buttons wrap into \(rows.map(\.count)) rows, each ending at the trailing edge, in order: "
                + "\(ends)", &ok)
        if stacked {
            let widths = buttons.map(\.frame.width)
            let keys = footer.hints.filter { !$0.isHidden }.map(\.frame.minX)
            check((widths.max() ?? 0) - (widths.min() ?? 0) <= pixel + 0.01
                    && (keys.max() ?? 0) - (keys.min() ?? 0) <= pixel + 0.01,
                  "\(what), the stacked buttons share one width and their keys one column: widths \(widths), "
                    + "keys at \(keys)", &ok)
        }
        check(footer.frame.height >= (buttons.map(\.frame.maxY).max() ?? 0) - 0.5,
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
        check(!harness.command(5), "a key the card has no button for is left alone", &ok)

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
        check(card.debugStatus.hasPrefix("Sending your answer")
                && card.debugButtonsEnabled == [false, false, false, false],
              "it says it is sending, and nothing else can be pressed: \(card.debugStatus)", &ok)
        check(harness.command(1) && harness.writes.invocations.count == 1, "a second \u{2318}1 sends nothing more", &ok)

        // The script's own refusal: shown as printed, and the card stays.
        harness.writes.complete(0, with: VegapunkSnapshotSelfTest.exited("", stderr: refusal, status: 1))
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
        // C16: one sentence in the card's words, and the script's own words
        // in a closed fold with Copy.
        let fold = card.debugOutputFold
        check(card.debugStatus == "Not sent: task grandline-palette-call stays held: the away-posture record exists."
                && card.shown?.taskID == palette && card.replyField.string == words
                && card.debugButtonsEnabled == [true, true, true, true],
              "C16: a refusal is one sentence, and the card stays open: \(card.debugStatus)", &ok)
        check(fold?.debugTitle == "What \(VegapunkActions.holdScriptName) said" && fold?.debugBlock == nil,
              "C16: what the script said waits in a closed fold: \(fold?.debugTitle ?? "no fold")", &ok)
        fold?.debugToggle()
        harness.settle()
        check(fold?.debugBlock?.debugText == refusal && fold?.debugBlock?.debugClipped == false,
              "C16: the fold opens on the script's whole output, its last line not cut: "
                + "\(fold?.debugBlock?.debugText ?? "nil")", &ok)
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
        check(card.settled && card.debugButtonsEnabled == [false, false, false, false] && card.draft == nil,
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
        let shown = lines(card)
        check(shown.first == "\u{2318}1 fm-captain-hold.sh answer \(widget) --decision-file <your answer> --release"
                && shown.count == 4 && shown[2] == "\u{2318}3 fm-captain-hold.sh answer \(widget) --decision-file "
                    + VegapunkActions.abandonFilePlaceholder
                && shown.last == "\u{2318}4 fm-captain-hold.sh hold \(widget) --reason 'revisit once the Developer ID lands' "
                    + "--until 2026-12-18",
              "a held work item releases on Approve, Abandon closes it, and the day starts at tomorrow: \(shown)", &ok)

        card.putAsideDate.debugPick(today)
        harness.command(4)
        check(card.debugStatus == "Pick a day after today to put it aside until (not 2026-12-17)."
                && harness.writes.invocations.isEmpty,
              "today is refused before anything runs: \(card.debugStatus)", &ok)

        card.putAsideDate.debugPick(day(24))
        check(lines(card).last?.hasSuffix("--until 2026-12-24") == true, "the box follows the day picked", &ok)
        harness.window.makeFirstResponder(card)
        check(harness.command(4), "\u{2318}4 is Save and defer", &ok)
        check(harness.writes.invocations.first.map { Array($0.arguments.dropFirst()) }
                == ["hold", widget, "--reason", "revisit once the Developer ID lands", "--until", "2026-12-24"]
                && (try? FileManager.default.contentsOfDirectory(atPath: harness.answers.path))?.isEmpty == true,
              "the run is the box's line, and writes no answer file", &ok)
        harness.writes.complete(0, with: VegapunkSnapshotSelfTest.exited(widget))
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
        check(card.debugStatus == "Deferred. firstmate holds \(widget) until 2026-12-24." && card.settled,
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
        check(harness.press(row: "attention:\(lane)") && card.debugStamp == "ATTENTION"
                && card.debugThemedLine == "SIGNAL FLAG" && card.debugButtonTitles == ["Open in Crew", "Read it again"]
                && !card.debugReplyShown,
              "an attention: \(card.debugStamp), \(card.debugButtonTitles)", &ok)
        check(lines(card) == ["\u{2318}1 fm-crew-state.sh \(lane)"], "its one command is a read: \(lines(card))", &ok)
        check(harness.command(1) && harness.writes.invocations.first?.arguments.last == lane,
              "\u{2318}1 reads the state again, with the setting off", &ok)
        harness.writes.complete(0, with: VegapunkSnapshotSelfTest.exited("state: unknown \u{00B7} worktree gone"))
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
        let entry = card.debugStateEntry
        check(card.debugStatus.isEmpty && entry?.debugPill == "Unknown" && entry?.debugWords == "worktree gone"
                && entry?.debugTime.hasPrefix("Read at ") == true,
              "C16: and shows what it read as an entry, a pill and words, not the printed line: "
                + "\(entry?.debugPill ?? "no entry") / \(entry?.debugTime ?? "") / \(entry?.debugWords ?? "")", &ok)
        check(harness.command(2) && harness.crewOpened == 1, "\u{2318}2 opens Crew", &ok)

        check(harness.press(row: "landed:grandline-whiteboard-sync") && card.debugStamp == "NOTE"
                && card.debugThemedLine == "SHIP\u{2019}S LOG" && card.debugButtonTitles == [VegapunkCardView.gotItTitle]
                && card.debugKeys == ["\u{2318}1"] && card.commandBox.debugCommandText.isEmpty,
              "a note: nothing to run, and Got it on \u{2318}1", &ok)
        check(harness.command(1) && card.isHidden && harness.page.debugSelectedID == nil,
              "Got it closes the card", &ok)
        harness.page.debugRefreshButton.performClick(nil)
        harness.snapshots.complete(1, with: VegapunkSnapshotSelfTest.exited(VegapunkSnapshotSelfTest.fullJSON))
        VegapunkSnapshotSelfTest.spin { !harness.source.isReading }
        check(card.isHidden && harness.page.debugSelectedID == nil, "and a refresh does not open one again", &ok)
    }

    // MARK: 7b - Critique, Abandon and Chat

    /// The study's three other ways out of a call: Chat opens the thread,
    /// Critique files a note asking for an independent review and keeps the
    /// call open, and Abandon answers, closing the call as dropped. On a held
    /// work item, where Approve releases the hold, Abandon never does.
    private static func checkCritiqueAbandonAndChat(_ ok: inout Bool) {
        print("\n-- Chat, Critique and Abandon --")
        AppSettings.shared.vegapunkAnswersCalls = true
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card, row = harness.page.debugCardRow, thread = harness.thread, window = harness.window
        check(card.shown?.taskID == palette && !row.isThreadOpen && card.debugChatShown,
              "fixture: the call is open with its thread closed, and offers Chat", &ok)

        // Chat, through its real button.
        card.chatButton.performClick(nil)
        harness.settle()
        check(row.isThreadOpen && !thread.isHidden && window.firstResponder === thread.replyField.textView,
              "Chat opens the thread, with the cursor in its reply", &ok)
        thread.collapseButton.performClick(nil)
        harness.settle()
        check(!row.isThreadOpen, "fixture: the thread is closed again", &ok)

        // Critique, on its key.
        window.makeFirstResponder(card)
        check(harness.command(2), "\u{2318}2 is Critique", &ok)
        let note = harness.notes.last
        check(harness.notes.count == 1 && note?.requestID.hasPrefix(VegapunkNoteRequest.threadPrefix) == true
                && note?.body.hasPrefix("About \(palette): ") == true
                && note?.body.hasSuffix(VegapunkCallWords.critique) == true,
              "Critique files a note about this call asking for an independent review: \(note?.body ?? "none")", &ok)
        noteRan(harness, 0, requestID: note?.requestID ?? "")
        VegapunkSnapshotSelfTest.spin { !thread.isSending }
        check(card.shown?.taskID == palette && !card.settled && harness.page.debugPopover.isOpen && row.isThreadOpen
                && harness.writes.invocations.allSatisfy { $0.arguments.dropFirst().first == "note" },
              "and the call stays open, its thread showing the note, with nothing answered", &ok)

        // Abandon, on a held work item.
        let widget = "grandline-widget-call"
        check(harness.press(row: "queued:\(widget)") && card.shown?.taskID == widget,
              "fixture: the held work item's card is open", &ok)
        let words = "We are going another way."
        harness.type(words)
        window.makeFirstResponder(card)
        check(harness.command(3), "\u{2318}3 is Abandon", &ok)
        let run = harness.writes.invocations.last
        let file = run?.arguments.count == 5 ? run?.arguments[4] : nil
        let sent = file.flatMap { FileManager.default.contents(atPath: $0) }.map { String(decoding: $0, as: UTF8.self) }
        check(run.map { Array($0.arguments.dropFirst()) } == ["answer", widget, "--decision-file", file ?? "-"],
              "Abandon answers without --release, so the work it gates does not go on: "
                + "\(run?.arguments.dropFirst() ?? [])", &ok)
        check(sent == VegapunkCallWords.abandon(reply: words) && sent?.hasPrefix(VegapunkCallWords.abandoned) == true,
              "in words that drop the call, then the captain's own: \(sent ?? "none")", &ok)
        harness.writes.complete(harness.writes.invocations.count - 1,
                                with: VegapunkSnapshotSelfTest.exited("answered: \(widget)"))
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
        check(card.debugStatus == "Abandoned. firstmate recorded it and closed \(widget)." && card.settled,
              "it says the call is closed as dropped: \(card.debugStatus)", &ok)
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

        // FA-B-04: the picks answered the old question and go. The words are
        // the captain's and stay, and the card says why the picks went.
        let third = Harness(json: optionsJSON(prompt: "Which palette for the menu bar?"), draftsFolder: drafts)
        defer { third.close() }
        check(third.card.questionViews.first?.cards.map(\.isSelected) == [false, false, false]
                && third.card.replyField.string == "and keep the lighthouse"
                && third.card.debugStatus == "The question changed. Your words were kept, and your picks were cleared.",
              "FA-B-04: a different question on the same call clears the picks, keeps the words, and says so: "
                + "\(third.card.replyField.string), \(third.card.debugStatus)", &ok)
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

        // While a card is open over the sea, the box under its scrim takes
        // no keys: I is left with the card, and Escape closes the card.
        window.makeFirstResponder(card)
        harness.key(34, "i")
        check(window.firstResponder === card && box.words.isEmpty && harness.page.debugPopover.isOpen,
              "I on an open card leaves the keys with the card, and types nothing", &ok)
        harness.key(53, "\u{1B}")
        check(!harness.page.debugPopover.isOpen && harness.page.debugSelectedID == nil
                && window.firstResponder === harness.page.debugStage,
              "Escape closes the card, and the page keeps the keys: \(String(describing: window.firstResponder))", &ok)
        harness.key(34, "i")
        check(window.firstResponder === box.textView && box.words.isEmpty,
              "I from the page puts the cursor in the box, and types nothing", &ok)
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
        check(window.firstResponder === harness.page.debugStage,
              "Escape in the box gives the keyboard back to the page", &ok)
        check(!box.takesDictationKey, "the box takes the Dictation key only while it has the focus", &ok)

        // A row with no card opens its facts over the sea, and the keys stay
        // on the row: Escape from it closes the facts, and I from it reaches
        // the box.
        check(harness.press(row: taskInFlight) && card.shown == nil && harness.page.debugPopover.isOpen,
              "fixture: a task in flight has no card, and its facts open over the sea", &ok)
        let focused = window.firstResponder as? NSView
        check(focused is HoverHighlightView && focused?.isDescendant(of: harness.page.debugRail) == true,
              "the keys stay on the picked row: \(String(describing: focused))", &ok)
        harness.key(53, "\u{1B}")
        check(!harness.page.debugPopover.isOpen && window.firstResponder === focused,
              "Escape from the row closes the facts, and the row keeps the keys", &ok)
        harness.key(34, "i")
        check(window.firstResponder === box.textView, "and I from the row puts the cursor in the box", &ok)
        window.makeFirstResponder(box.textView)
        check(box.takesDictationKey == window.isKeyWindow,
              "with the focus, it takes the key in the key window (this window is key: \(window.isKeyWindow))", &ok)
    }

    // MARK: 13 - the first mate's reply, as a card

    /// A round's label shows its header line and at most `lines` of its
    /// words (nil: every word), measured against fresh labels holding the
    /// same words at the same width. The fixture must run past the cap, or
    /// the check could not fail.
    private static func checkLines(_ label: NSTextField, shows lines: Int?, past cap: Int, _ what: String,
                                   _ ok: inout Bool) {
        func height(_ most: Int) -> CGFloat {
            let twin = NSTextField(wrappingLabelWithString: "")
            twin.maximumNumberOfLines = most
            twin.attributedStringValue = label.attributedStringValue
            twin.preferredMaxLayoutWidth = label.frame.width
            return twin.fittingSize.height
        }
        let every = height(0), capped = height(cap + 1), shown = label.frame.height
        check(label.frame.width > 100 && every > capped + 8,
              "fixture: \(what) runs past \(cap) lines: \(every)pt against \(capped)pt", &ok)
        let expected = lines.map { height($0 + 1) } ?? every
        let said = lines.map { $0 == 1 ? "its header and one line, cut there" : "its header and \($0) lines, cut there" }
            ?? "every line"
        check(abs(shown - expected) <= 1, "\(what) shows \(said): \(shown)pt of \(every)pt", &ok)
    }

    /// The page on screen, as a real occlusion change says so.
    private static func showOnScreen(_ harness: Harness) {
        harness.page.debugWindowOnScreen = true
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: harness.window)
        harness.settle()
    }

    /// `VegapunkLineSelfTest.replyReceiptsJSON`, or `base`, with one more box
    /// note taken and replied to, its reply the newest. `reply` is the
    /// reply's words as JSON writes them, in place of the stock question or
    /// note.
    private static func receipts(addingReply cursor: Int, asks: Bool, id: String? = nil, requestID: String? = nil,
                                 words: String? = nil, reply: String? = nil) -> VegapunkInboxReceipts? {
        VegapunkLineSelfTest.decoded(receiptsJSON(addingReply: cursor, asks: asks, id: id, requestID: requestID,
                                                  words: words, reply: reply))
    }

    private static func receiptsJSON(addingReply cursor: Int, asks: Bool, id: String? = nil, requestID: String? = nil,
                                     words: String? = nil, reply: String? = nil,
                                     to base: String = VegapunkLineSelfTest.replyReceiptsJSON) -> String {
        let id = id ?? "17977009\(cursor)-new"
        let requestID = requestID ?? "grandline:vegapunk:line:\(id)"
        let body = words ?? "A note \(cursor)."
        let reply = reply ?? (asks ? "Should I start on it now?" : "It is done.")
        let note = #"{"id": "\#(id)", "at": "2026-12-19T11:\#(cursor):00Z", "source": "text", "#
            + #""request_id": "\#(requestID)", "body": "\#(body)", "acknowledged": true, "#
            + #""announced": true, "reply": {"id": "\#(id)", "at": "2026-12-19T11:\#(cursor):30Z", "#
            + #""body": "\#(reply)", "cursor": "0000000000\#(cursor)"}}, "#
        return base
            .replacingOccurrences(of: #""handled": ["#, with: #""handled": ["# + note)
            .replacingOccurrences(of: #""reply_cursor": "\d{12}""#, with: #""reply_cursor": "0000000000\#(cursor)""#,
                                  options: .regularExpression)
    }

    /// FA-O-04: where VoiceOver's focus lands on the page, and what it finds
    /// there. The card and the page both take the keyboard focus, and neither
    /// was an accessibility element, so the window reported itself as focused
    /// and VoiceOver said nothing when a decision opened. The sea, the open
    /// card and the reply card are walked for the five things
    /// `AccessibilitySelfTest.trips(in:)` names.
    private static func checkWhatVoiceOverHears(_ ok: inout Bool) {
        print("\n-- FA-O-04: what VoiceOver hears on the page --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let page = harness.page, card = harness.card, window = harness.window
        guard page.debugSelectedID != nil, !card.isHidden else {
            return fail("FA-O-04: fixture - no call's card opened, so the card check is vacuous", &ok)
        }
        window.makeFirstResponder(card)
        let focused = window.accessibilityFocusedUIElement as AnyObject?
        let label: String = card.accessibilityLabel() ?? ""
        check(focused === card && card.isAccessibilityElement() && card.accessibilityRole() == .group
                && label.hasPrefix("Decision, ") && label.contains(card.debugHeadline) && !card.debugHeadline.isEmpty,
              "FA-O-04: a focused card is the group VoiceOver lands on, named by its kind and headline: \(label)", &ok)
        window.makeFirstResponder(page.debugStage)
        let stage = window.accessibilityFocusedUIElement as AnyObject?
        check(stage === page.debugStage && page.debugStage.accessibilityLabel() == "Vegapunk",
              "FA-O-04: the page itself, focused, is the Vegapunk group, not the window", &ok)
        let trips = AccessibilitySelfTest.trips(in: page.view)
        check(trips.isEmpty, "FA-O-04: the page with a call open trips VoiceOver: \(trips)", &ok)
        let cancelled = card.accessibilityPerformCancel()
        harness.settle()
        check(cancelled && page.debugSelectedID == nil && !page.debugPopover.isOpen,
              "FA-O-04: VoiceOver's Cancel closes the card, as Escape and a click on the dimmed sea do", &ok)

        let replies = Harness(json: VegapunkSnapshotSelfTest.fullJSON, receipts: VegapunkLineSelfTest.replyReceiptsJSON,
                              opensFirstCall: false)
        defer { replies.close() }
        VegapunkSnapshotSelfTest.spin { replies.box.roundViews.count == 2 }
        showOnScreen(replies)
        guard replies.page.debugReplyCard != nil else {
            return fail("FA-O-04: fixture - the reply card never opened", &ok)
        }
        let reply: String = replies.card.accessibilityLabel() ?? ""
        check(replies.window.accessibilityFocusedUIElement as AnyObject? === replies.card && reply.hasPrefix("Decision, "),
              "FA-O-04: an opened reply card has VoiceOver's focus and says it is a decision: \(reply)", &ok)
        let replyTrips = AccessibilitySelfTest.trips(in: replies.page.view)
        check(replyTrips.isEmpty, "FA-O-04: the page with the reply card open trips VoiceOver: \(replyTrips)", &ok)
    }

    private static func checkTheReplyCard(_ ok: inout Bool) {
        print("\n-- the first mate's reply, as a card --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, receipts: VegapunkLineSelfTest.replyReceiptsJSON,
                              opensFirstCall: false)
        defer { harness.close() }
        let page = harness.page, card = harness.card, box = harness.box, window = harness.window
        let askID = VegapunkLineSelfTest.askID, tellID = VegapunkLineSelfTest.tellID
        let askReply = VegapunkLineSelfTest.askReply
        VegapunkSnapshotSelfTest.spin { box.roundViews.count == 2 }
        check(page.debugReplyCard == nil && !page.debugPopover.isOpen,
              "off screen, a new reply waits: nothing opens that nobody can see", &ok)
        // Each check compares plain values: CI's compiler gives up on long
        // chains of optionals.
        let askWords: String = box.roundViews.first(where: { $0.round.id == askID })?.replyLabel.stringValue ?? ""
        let askButton: String = box.roundViews.first(where: { $0.round.id == askID })
            .map { $0.openButton.isHidden ? "" : $0.openButton.title } ?? ""
        check(askWords.hasPrefix("The first mate asks you \u{00B7} ") && askWords.contains(" \u{00B7} new\n")
                && askButton == "Answer",
              "in the box, the question says it asks, and offers Answer: \(askWords) [\(askButton)]", &ok)

        showOnScreen(harness)
        let opened: String = page.debugReplyCard?.id ?? ""
        check(opened == "reply:\(askID)" && page.debugPopover.isOpen && page.debugSelectedID == nil
                && window.firstResponder === card,
              "on screen, the newest reply opens by itself over the island, and takes the keys: \(opened)", &ok)

        // The study's card.
        let note = VegapunkLineSelfTest.decoded(VegapunkLineSelfTest.replyReceiptsJSON)?.note(id: askID)
        let asked = note?.at.map { WorkspaceSignals.clock($0) } ?? "?"
        let replied = note?.reply?.at.map { "\(VegapunkReplyCards.day($0)), \(WorkspaceSignals.clock($0))" } ?? "?"
        check(card.debugStamp == "DECISION" && card.debugStampDetail == "\(askID) \u{00B7} FIRSTMATE"
                && card.debugThemedLine == "CAPTAIN\u{2019}S CALL \u{00B7} \(replied.uppercased())",
              "a question is a decision, its poster dated by the reply: \(card.debugStamp) \(card.debugStampDetail) "
                + card.debugThemedLine, &ok)
        check(card.debugHeadline == VegapunkReplyCards.askHeadline && card.debugBody == askReply
                && card.debugYouAsked == "You asked \u{00B7} \(asked)\n\u{201C}Build a page for the release notes.\u{201D}",
              "You asked, with when, the captain's note, then the question: \(card.debugYouAsked)", &ok)
        check(card.debugReplyShown && card.debugReplyCaption == "Your answer, in words" && !card.debugChatShown
                && card.debugClosing == VegapunkReplyCards.asksClosing,
              "an answer field, and no Chat: \(card.debugReplyCaption)", &ok)
        let titles: [String] = card.debugButtonTitles, keys: [String] = card.debugKeys
        check(titles == ["Not now", "Send the answer"] && keys == ["", ""]
                && card.commandBox.debugLines.map(\.key) == ["\u{2318}1", "\u{2318}2"],
              "Not now and Send the answer, on \u{2318}2 and \u{2318}1: \(titles) \(keys)", &ok)
        check(!page.debugAnsweringNoticeShown && page.debugDetail.isHidden && !AppSettings.shared.vegapunkAnswersCalls
                && card.debugButtonsEnabled == [true, true],
              "with answering off nothing says so: a note answers nothing firstmate holds", &ok)
        checkThePartsFit(card, "the reply card", &ok)
        let room = page.debugPopover.bounds.insetBy(dx: -0.5, dy: -0.5)
        check(room.contains(card.convert(card.bounds, to: page.debugPopover)),
              "the card sits inside the popover: \(card.frame) in \(page.debugPopover.bounds)", &ok)
        harness.key(36, "\r")
        check(!harness.page.debugCardRow.isThreadOpen && page.debugReplyCard != nil,
              "Return opens no thread: the card is the thread", &ok)

        // Not now keeps what was typed, and Answer in the box brings it back.
        harness.key(15, "r")
        check(window.firstResponder === card.replyField.textView, "R puts the cursor in the answer", &ok)
        harness.type("A first")
        let digest = card.shown?.questionDigest ?? ""
        check(harness.command(2) && !page.debugPopover.isOpen && page.debugReplyCard == nil && harness.notes.isEmpty,
              "Not now, \u{2318}2, closes it and sends nothing", &ok)
        let drafts = VegapunkDraftStore(directory: harness.draftsFolder)
        check(drafts.draft(for: "reply:\(askID)", question: digest)?.reply == "A first",
              "what was typed is kept as the reply's draft", &ok)
        box.roundViews.first { $0.round.id == askID }?.openButton.performClick(nil)
        let reopened: String = page.debugReplyCard?.id ?? ""
        check(reopened == "reply:\(askID)" && card.replyField.string == "A first" && window.firstResponder === card,
              "Answer in the box opens it again, with the draft: \(reopened)", &ok)

        // Sending: a note on the inbox path, naming the note it answers.
        card.replyField.string = ""
        harness.type("")
        window.makeFirstResponder(card)
        check(harness.command(1) && harness.notes.isEmpty && card.debugStatus == "Write your answer first."
                && window.firstResponder === card.replyField.textView,
              "nothing to send: it says so and points at the field: \(card.debugStatus)", &ok)
        let words = "The crew reads it. A page."
        harness.type(words)
        let expected = VegapunkNoteBody.answer(noteID: askID, reply: askReply, words: words)
        check(card.commandBox.debugPreview == expected
                && card.commandBox.debugCaption.hasPrefix("The first mate gets this note")
                && card.commandBox.debugCommandText.contains(VegapunkActions.displayNote()),
              "the box shows the note the first mate gets: \(card.commandBox.debugPreview.debugDescription)", &ok)
        AppSettings.shared.vegapunkAnswersCalls = false
        AppLockGate.shared.setLocked(true)
        harness.command(1)
        check(harness.notes.isEmpty && card.debugStatus == VegapunkActions.NoteRefusal.locked.message,
              "the lock refuses it, and nothing runs: \(card.debugStatus)", &ok)
        AppLockGate.shared.setLocked(false)
        check(harness.command(1) && harness.notes.count == 1, "\u{2318}1 sends it, with answering off", &ok)
        let id: String = harness.notes.first?.requestID ?? ""
        let sentBody: String = harness.notes.first?.body ?? ""
        let named: String = VegapunkNoteRequest.answeredNoteID(id) ?? ""
        check(named == askID && sentBody == expected,
              "one note, its request id and its first line naming the note it answers: \(id)", &ok)
        check(harness.writes.invocations.first.map { !$0.arguments.contains { $0.contains(words) } } == true,
              "the words are never in argv", &ok)
        check(card.debugStatus == "Sending your answer to the first mate\u{2026}"
                && card.debugButtonsEnabled == [false, false],
              "while it runs nothing else can be pressed: \(card.debugStatus)", &ok)
        check(harness.command(1) && harness.notes.count == 1, "a second \u{2318}1 sends nothing more", &ok)
        let reads = harness.lines.invocations.count
        noteRan(harness, 0, requestID: id)
        VegapunkSnapshotSelfTest.spin { card.sending == nil }
        check(card.debugStatus == VegapunkController.answerSentWords && card.settled
                && !card.replyField.textView.isEditable && card.replyField.string == words,
              "a sent answer says so, and the card keeps what was sent: \(card.debugStatus)", &ok)
        check(VegapunkDraftStore(directory: harness.draftsFolder).file.drafts["reply:\(askID)"] == nil,
              "and no draft is left", &ok)
        VegapunkSnapshotSelfTest.spin { harness.lines.invocations.count > reads }
        VegapunkSnapshotSelfTest.spin { box.roundViews.last?.round.isAnswerToReply == true }
        let answerIsShown: Bool = box.roundViews.last?.round.isAnswerToReply ?? false
        let answerWords: String = box.roundViews.last?.round.words ?? ""
        let answerHeader: String = box.roundViews.last?.askLabel.stringValue ?? ""
        check(answerIsShown && answerWords == words && answerHeader.hasPrefix("You answered the first mate \u{00B7} "),
              "the answer joins the box as the captain wrote it: \(answerHeader)", &ok)
        let questionStays: Bool = box.roundViews.contains { $0.round.id == askID }
        check(!questionStays && harness.line.seenCursor == "000000000022",
              "and the question it answers leaves the box, kept as seen: \(harness.line.seenCursor)", &ok)

        window.makeFirstResponder(card)
        harness.key(53, "\u{1B}")
        check(!page.debugPopover.isOpen && page.debugReplyCard == nil, "Escape closes it", &ok)
        let before = harness.lines.invocations.count
        harness.line.refresh()
        VegapunkSnapshotSelfTest.spin { harness.lines.invocations.count > before }
        harness.turn()
        check(page.debugReplyCard == nil && !page.debugPopover.isOpen, "a read that follows never opens it again", &ok)

        // A reply that asks nothing: the study's note.
        let tellRound = box.roundViews.first { $0.round.id == tellID }
        let tellWords: String = tellRound?.replyLabel.stringValue ?? ""
        let tellButton: String = tellRound.map { $0.openButton.isHidden ? "" : $0.openButton.title } ?? ""
        check(tellWords.hasPrefix("The first mate replied \u{00B7} ") && tellButton == "Open",
              "a reply that asks nothing waits in the box with Open: \(tellWords) [\(tellButton)]", &ok)
        tellRound?.openButton.performClick(nil)
        harness.settle()
        let told: String = page.debugReplyCard?.id ?? ""
        let gotIt: [String] = card.debugButtonTitles
        check(told == "reply:\(tellID)" && card.debugStamp == "NOTE" && gotIt == ["Got it"] && !card.debugReplyShown,
              "Open shows it as the study's note: \(told) \(card.debugStamp) \(gotIt)", &ok)
        check(card.debugBody == VegapunkLineSelfTest.tellReply && card.debugClosing == VegapunkReplyCards.noteClosing
                && card.debugThemedLine.hasPrefix("SHIP\u{2019}S LOG \u{00B7} ") && card.debugStatus.isEmpty,
              "the reply, the study's closing line and the ship's log: \(card.debugThemedLine)", &ok)
        checkThePartsFit(card, "the reply note", &ok)
        check(harness.command(1) && !page.debugPopover.isOpen && page.debugReplyCard == nil,
              "Got it, \u{2318}1, closes it", &ok)
        let tellStays: Bool = box.roundViews.contains { $0.round.id == tellID }
        check(!tellStays, "and the reply leaves the box: the captain has read it", &ok)

        // The captain's own way: a note from the box, then its reply. The
        // box's "Sent." goes, and the reply opens as a card.
        let boxWords = "Is the palette call done?"
        harness.typeInBox(boxWords)
        harness.key(36, "\r")
        let boxNote = harness.notes.last
        noteRan(harness, 1, requestID: boxNote?.requestID ?? "")
        VegapunkSnapshotSelfTest.spin { !box.isSending }
        let boxBody: String = boxNote?.body ?? ""
        check(boxBody == boxWords && box.debugStatus == "Sent. The first mate has your note.",
              "fixture: the box says its note was sent: \(box.debugStatus)", &ok)
        guard let replied = receipts(addingReply: 30, asks: false, id: "1797600700-box1",
                                     requestID: boxNote?.requestID, words: boxWords) else {
            fail("fixture: the reply to the box's note should decode", &ok)
            return
        }
        harness.line.debugSettle(replied)
        check(box.debugStatus.isEmpty, "once the first mate replies, Sent. goes: the round says so", &ok)
        let boxReply: String = page.debugReplyCard?.id ?? ""
        check(boxReply == "reply:1797600700-box1" && card.debugBody == "It is done."
                && card.debugYouAsked.hasSuffix("\u{201C}\(boxWords)\u{201D}") && window.firstResponder === card,
              "and the reply to the note just sent opens over the island: \(boxReply)", &ok)
        // Got it by a click on the button, as the captain did.
        card.buttons.first?.performClick(nil)
        harness.settle()
        let left: [String] = box.roundViews.map(\.round.id)
        let answerWaits: Bool = box.roundViews.last?.round.reply == VegapunkRound.Reply.waiting
        check(!page.debugPopover.isOpen && left == ["1797600700-box0"] && answerWaits
                && harness.line.seenCursor == "000000000030",
              "clicking Got it takes the note and its reply out of the box, and keeps the reply as seen; only the "
                + "answer still with the first mate is left: \(left)", &ok)
    }

    /// The captain's report after PR 676, end to end on the page: a first
    /// launch keeps an earlier session's conversation out of the box, a reply
    /// the captain pressed Got it on leaves it, and a quit with the page open
    /// leaves the next launch with nothing old in it.
    private static func checkTheBoxKeepsOnlyWhatIsOpen(_ ok: inout Bool) {
        print("\n-- the box keeps only what is still open --")
        let drafts = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fm-vegapunk-view-relaunch-\(UUID().uuidString)", isDirectory: true)
        defer { VegapunkSnapshotSelfTest.remove(drafts) }
        // A first launch: the desk kept no cursor, and the inbox already
        // holds an earlier session's question and note.
        let first = Harness(json: VegapunkSnapshotSelfTest.fullJSON, draftsFolder: drafts,
                            receipts: VegapunkLineSelfTest.replyReceiptsJSON, opensFirstCall: false, deskCursor: nil)
        var firstOpen = true
        defer { if firstOpen { first.close() } }
        let page = first.page, box = first.box, card = first.card, window = first.window
        VegapunkSnapshotSelfTest.spin { first.line.reading.isCurrent }
        check(first.line.reading.receipts?.note(id: VegapunkLineSelfTest.askID)?.reply != nil,
              "fixture: the inbox holds an earlier question", &ok)
        showOnScreen(first)
        let atLaunch: [String] = box.roundViews.map(\.round.id)
        check(atLaunch.isEmpty && !box.debugSaidShown && page.debugReplyCard == nil && !page.debugPopover.isOpen,
              "an earlier session's question and note stay out of the box, and nothing opens by itself: \(atLaunch)",
              &ok)
        let kept = VegapunkDeskStore(directory: drafts).replyCursor
        check(first.line.sessionCursor == "000000000023" && kept == "000000000023",
              "the first read started the session at the inbox's present, and kept it: \(kept)", &ok)

        // The captain's flow: a note from the box, the reply, Got it.
        let words = "Draft a one-page summary of this week\u{2019}s release notes."
        first.typeInBox(words)
        first.key(36, "\r")
        let sentID: String = first.notes.last?.requestID ?? ""
        noteRan(first, 0, requestID: sentID)
        VegapunkSnapshotSelfTest.spin { !box.isSending }
        let waiting: [String] = box.roundViews.map(\.round.words)
        check(waiting == [words], "the note sits in the box while it is with the first mate: \(waiting)", &ok)
        let repliedJSON = receiptsJSON(addingReply: 30, asks: false, id: "1797600700-box0", requestID: sentID,
                                       words: words)
        guard let replied = VegapunkLineSelfTest.decoded(repliedJSON) else {
            fail("fixture: the reply to the box's note should decode", &ok)
            return
        }
        first.line.debugSettle(replied)
        let opened: String = page.debugReplyCard?.id ?? ""
        check(opened == "reply:1797600700-box0" && card.debugButtonTitles == [VegapunkCardView.gotItTitle],
              "its reply opens by itself, as a note: \(opened)", &ok)
        card.buttons.first?.performClick(nil)
        first.settle()
        let afterGotIt: [String] = box.roundViews.map(\.round.id)
        check(!page.debugPopover.isOpen && afterGotIt.isEmpty && !box.debugSaidShown,
              "after Got it the box keeps nothing: no Answer, no Open, no note and no reply: \(afterGotIt)", &ok)
        check(VegapunkDeskStore(directory: drafts).replyCursor == "000000000030",
              "and the reply is kept as seen at once, before the page is left", &ok)

        // A question later in the session, closed with Escape: it keeps its
        // round, since nothing was decided.
        // firstmate still lists the note the captain sent, with its reply.
        let laterJSON = receiptsJSON(addingReply: 31, asks: true, id: "1797600701-box1", to: repliedJSON)
        guard let later = VegapunkLineSelfTest.decoded(laterJSON) else {
            fail("fixture: the later reply should decode", &ok)
            return
        }
        first.line.debugSettle(later)
        let asked: String = page.debugReplyCard?.id ?? ""
        check(asked == "reply:1797600701-box1", "a later question opens by itself: \(asked)", &ok)
        window.makeFirstResponder(card)
        first.key(53, "\u{1B}")
        let open: [String] = box.roundViews.map { $0.openButton.isHidden ? "" : $0.openButton.title }
        check(!page.debugPopover.isOpen && open == [VegapunkRoundView.answerTitle],
              "Escape closes it and the question stays in the box with Answer: \(open)", &ok)

        // Quit with the page on screen: no viewDidDisappear comes, and the
        // replies on screen are still kept as seen.
        check(VegapunkDeskStore(directory: drafts).replyCursor == "000000000030",
              "fixture: the open question is not seen yet", &ok)
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
        let quitKept = VegapunkDeskStore(directory: drafts).replyCursor
        check(quitKept == "000000000031", "quitting with the page open keeps every reply on it as seen: \(quitKept)",
              &ok)
        first.close()
        firstOpen = false

        // The next launch: nothing from the last session.
        let second = Harness(json: VegapunkSnapshotSelfTest.fullJSON, draftsFolder: drafts, receipts: laterJSON,
                             opensFirstCall: false)
        defer { second.close() }
        VegapunkSnapshotSelfTest.spin { second.line.reading.isCurrent }
        showOnScreen(second)
        let relaunched: [String] = second.box.roundViews.map(\.round.id)
        check(relaunched.isEmpty && second.page.debugReplyCard == nil && second.line.sessionCursor == "000000000031",
              "a relaunch shows none of it, and opens nothing: \(relaunched)", &ok)
    }

    /// The second half of the same report: firstmate's ask had no question
    /// mark, so it opened as a note with only Got it. Marked with
    /// `Question:`, it is a question the captain answers from its card.
    private static func checkAMarkedQuestion(_ ok: inout Bool) {
        print("\n-- a reply marked Question: is answered from its card --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, opensFirstCall: false)
        defer { harness.close() }
        let page = harness.page, card = harness.card, box = harness.box
        showOnScreen(harness)
        let noteID = "1797600702-mark"
        let question = "Reply here if the reverted commits belong in it, otherwise say go."
        let preamble = "Got it, the hotfix branch. I will list what shipped."
        let written = preamble + "\nQuestion: " + question
        check(!written.contains("?"), "fixture: the reply has no question mark", &ok)
        let json = written.replacingOccurrences(of: "\n", with: "\\n")
        guard let marked = receipts(addingReply: 32, asks: false, id: noteID, reply: json) else {
            fail("fixture: the marked reply should decode", &ok)
            return
        }
        harness.line.debugSettle(marked)
        let opened: String = page.debugReplyCard?.id ?? ""
        let titles: [String] = card.debugButtonTitles
        check(opened == "reply:\(noteID)" && card.debugStamp == "DECISION" && card.debugReplyShown
                && titles == [VegapunkReplyCards.notNowTitle, VegapunkReplyCards.sendTitle],
              "it opens as a question with an answer field, Not now and Send the answer: \(card.debugStamp) \(titles)",
              &ok)
        check(card.debugBody == written && card.debugHeadline == VegapunkReplyCards.askHeadline,
              "the card shows the reply as it was written", &ok)
        let round: VegapunkRoundView? = box.roundViews.first { $0.round.id == noteID }
        let button: String = round?.openButton.title ?? ""
        check(button == VegapunkRoundView.answerTitle, "and its round in the box offers Answer: \(button)", &ok)
        // The box's one line is the question, not the line before it.
        let painted: String = round?.replyLabel.stringValue ?? ""
        check(painted.hasSuffix("\n" + question) && !painted.contains(preamble),
              "the round's one line is the question it asks: \(painted.debugDescription)", &ok)
        harness.type("Go.")
        check(harness.command(1) && harness.notes.count == 1, "\u{2318}1 sends the answer", &ok)
        let body: String = harness.notes.first?.body ?? ""
        let requestID: String = harness.notes.first?.requestID ?? ""
        let named: String = VegapunkNoteRequest.answeredNoteID(requestID) ?? ""
        check(named == noteID && body == "\(VegapunkNoteBody.answerLead)\(noteID): \(question)\n\nGo.",
              "the answer goes back on the note path, naming the note and quoting the question: "
                + "\(body.debugDescription)", &ok)
    }

    private static func checkWhenAReplyWaits(_ ok: inout Bool) {
        print("\n-- when a reply waits in the box --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, receipts: VegapunkLineSelfTest.replyReceiptsJSON,
                              opensFirstCall: false)
        defer { harness.close() }
        let page = harness.page, box = harness.box
        VegapunkSnapshotSelfTest.spin { box.roundViews.count == 2 }
        // The box has words: the captain is writing, so nothing opens.
        harness.typeInBox("half a thought")
        showOnScreen(harness)
        check(page.debugReplyCard == nil && !page.debugPopover.isOpen,
              "words in the box hold a new reply back", &ok)
        box.words = ""
        harness.settle()
        guard let second = receipts(addingReply: 24, asks: true), let third = receipts(addingReply: 25, asks: true),
              let fourth = receipts(addingReply: 26, asks: false) else {
            fail("fixture: the added replies should decode", &ok)
            return
        }
        // Passed over once, it does not open later by itself.
        harness.line.debugSettle(VegapunkLineSelfTest.decoded(VegapunkLineSelfTest.replyReceiptsJSON) ?? second)
        check(page.debugReplyCard == nil, "a reply passed over stays in the box, however often it is read", &ok)

        // A card open: the captain is deciding something, so nothing opens.
        let first = page.debugDesk.defaultSelection ?? ""
        check(harness.press(row: first), "fixture: a call's card is open", &ok)
        harness.line.debugSettle(second)
        let shownID: String = harness.card.shown?.id ?? ""
        check(page.debugSelectedID == first && page.debugReplyCard == nil
                && !shownID.hasPrefix(VegapunkReplyCards.idPrefix),
              "a call's open card holds a new reply back: \(shownID)", &ok)
        harness.key(53, "\u{1B}")
        check(!page.debugPopover.isOpen && page.debugReplyCard == nil,
              "and closing the call does not bring it up after", &ok)

        // The recording microphone holds it back too.
        box.talkButton.performClick(nil)
        check(page.debugDictation.isRecording, "fixture: the box's microphone records", &ok)
        harness.line.debugSettle(third)
        check(page.debugReplyCard == nil, "the microphone recording holds a new reply back", &ok)
        box.talkButton.performClick(nil)
        page.debugDictation.dictationDelivered("")
        box.words = ""
        harness.settle()
        check(!page.debugDictation.isRecording && box.words.isEmpty, "fixture: the microphone stopped, the box empty", &ok)

        // Free: the next one opens, a note as a note.
        harness.line.debugSettle(fourth)
        let next: String = page.debugReplyCard?.id ?? ""
        check(next == "reply:1797700926-new" && harness.card.debugStamp == "NOTE",
              "with nothing open and nothing in the box, the next reply opens: \(next)", &ok)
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
            check(item?.round.reply == .waiting && item?.askWords.writtenText.contains("Why warm and not cool?") == true
                    && item?.askWords.writtenText.contains("About ") == false
                    && item?.askLabel.stringValue.hasPrefix("You") == true,
                  "the thread shows the captain's own words under its header, waiting on the first mate: "
                    + "\(item?.askLabel.stringValue ?? "") / \(item?.askWords.writtenText ?? "")", &ok)
            var arrangements: Set<Bool> = []
            for width: CGFloat in [660, 800, 960, 1280, 1512.5, 1800] {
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

            // The thread shows every word: nothing else shows a thread's
            // notes and replies in full.
            let longWords = String(repeating: "A long reply about the palette and the lock screen. ", count: 30)
            let longItem = VegapunkRound(id: "long-thread", words: longWords, at: Date(),
                                         taskID: palette, requestID: nil,
                                         reply: .replied(longWords, at: Date(), isNew: false))
            thread.show(taskID: palette, items: [longItem], draft: nil)
            harness.settle()
            if let shown = thread.itemViews.first {
                checkEveryLine(shown.askWords, past: 6, "a thread's note", &ok)
                checkEveryLine(shown.replyWords, past: 12, "a thread's reply", &ok)
            } else {
                fail("the long thread item was not drawn", &ok)
            }
            checkTheThreadsChips(harness, &ok)
        }
    }

    /// A thread's words show every line: no fold, and as tall as their text.
    /// The fixture must run past `cap` lines, or the check could not fail.
    private static func checkEveryLine(_ words: VegapunkRichText, past cap: Int, _ what: String,
                                       _ ok: inout Bool) {
        let lines = words.debugTextViews.first?.lineBounds().count ?? 0
        let content = words.debugTextViews.first?.contentHeight() ?? 0
        check(lines > cap, "fixture: \(what) runs past \(cap) lines: \(lines) lines", &ok)
        check(!words.debugFolds && words.frame.height >= content - 1 && content > 0,
              "\(what) shows every line, unfolded: \(words.frame.height)pt for \(content)pt of text", &ok)
    }

    /// C21: a thread's messages carry the card's chips, shortened to the
    /// panel, and a reply's "Question:" reads on a line of its own.
    private static func checkTheThreadsChips(_ harness: Harness, _ ok: inout Bool) {
        let thread = harness.thread
        let link = "http://127.0.0.1:4387/session/9a1b77c0de41e2aa"
        let reply = "Done. The page is at \(link) and the notes are in data/vegapunk-notes/report.md. "
            + "Question: do you want the Mermaid version of the flow too?"
        let item = VegapunkRound(id: "chips-thread", words: "See \(link) please.", at: Date(), taskID: palette,
                                 requestID: nil, reply: .replied(reply, at: Date(), isNew: false))
        // The notes are not on this Mac.
        VegapunkPathCheck.shared.forgetForTests()
        VegapunkPathCheck.existsOverrideForTests = { _ in false }
        defer {
            VegapunkPathCheck.existsOverrideForTests = nil
            VegapunkPathCheck.shared.forgetForTests()
        }
        thread.show(taskID: palette, items: [item], draft: nil)
        harness.settle()
        guard let shown = thread.itemViews.first else {
            fail("C21: the thread drew no message", &ok)
            return
        }
        let askChips = shown.askWords.chips
        let replyChips = shown.replyWords.chips
        VegapunkSnapshotSelfTest.spin { replyChips.last?.reveal != .checking }
        harness.settle()
        let missing = replyChips.last
        var revealable = false
        if case .reveal? = missing?.model.main { revealable = true }
        check(revealable, "fixture: the reply's path is one Show in Finder could reach", &ok)
        check(missing?.reveal == .missing && missing?.debugShowsMain == false
                && missing?.debugTooltip?.hasSuffix("\nNot found on this Mac. Copy still works.") == true,
              "C2: a path not on this Mac offers no Show in Finder, and its tooltip says why: "
                + "\(missing?.debugTooltip ?? "none")", &ok)
        check(askChips.map(\.model.kind) == [.link] && replyChips.map(\.model.kind) == [.link, .path],
              "C21: the note's link and the reply's link and path are chips: "
                + "\(askChips.map(\.model.kind)) / \(replyChips.map(\.model.kind))", &ok)
        check((askChips + replyChips).allSatisfy { $0.width == .narrow && $0.superview != nil },
              "C21: every chip in the thread is the narrow one, hosted in the words", &ok)
        let board = replyChips.first, notes = replyChips.last
        check(askChips.first?.debugName == "Lavish board" && board?.debugName == "Lavish board"
                && board?.debugValue.isEmpty == true && notes?.debugName.isEmpty == true
                && notes?.debugValue == "data/vegapunk-notes/report.md",
              "C21: a narrow chip says its name, or its value when it has none, never icons alone: "
                + "\(board?.debugName ?? "-") / \(notes?.debugValue ?? "-")", &ok)
        let cut = (askChips + replyChips).flatMap(\.debugCutShort)
        check(cut.isEmpty && (notes?.frame.width ?? 0) <= shown.frame.width,
              "C21: and draws it whole, or as short as its line needs: cut \(cut)", &ok)
        let lines = shown.replyWords.plainText.components(separatedBy: "\n")
        check(lines.last == "Question: do you want the Mermaid version of the flow too?",
              "C21: the reply's question starts a line of its own: \(lines)", &ok)
    }

    private static func checkTheBoxLayout(_ ok: inout Bool) {
        for scale: CGFloat in [1, 2] {
            print("\n-- the message box's frames at \(Int(scale))x --")
            let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, backingScale: scale, opensFirstCall: false)
            defer { harness.close() }
            let box = harness.box, window = harness.window, page = harness.page, scene = page.debugScene
            let pixel = 1 / window.backingScaleFactor
            let inset = VegapunkController.edgeInset
            check(window.backingScaleFactor == scale, "fixture: the window lays out at \(window.backingScaleFactor)x",
                  &ok)
            let sizes = [NSSize(width: 960, height: 1100), NSSize(width: 1512.5, height: 900),
                         NSSize(width: 1800, height: 620), NSSize(width: 700, height: 620)]
            for size in sizes {
                window.setContentSize(size)
                harness.settle()
                let content = window.contentView?.frame.size ?? .zero
                check(abs(content.width - size.width) <= pixel && abs(content.height - size.height) <= pixel,
                      "at \(size) the window keeps its size: \(content)", &ok)
                let stage = page.debugStage.bounds
                let frame = box.frame
                let expected = min(VegapunkLineView.maximumWidth, stage.width - 2 * inset)
                check(abs(frame.width - expected) <= pixel && abs(frame.midX - stage.midX) <= pixel
                        && abs(frame.minY - inset) <= pixel,
                      "at \(size) the box floats \(inset)pt over the page's foot, centred and \(frame.width)pt wide "
                        + "(expected \(expected)): \(frame)", &ok)
                check(!box.debugSaidShown && abs(frame.height - box.well.frame.height) <= pixel
                        && frame.maxY + VegapunkController.bandGap <= VegapunkSceneView.minimumBand + pixel
                        && abs(scene.clearance.band - VegapunkSceneView.minimumBand) <= pixel,
                      "at \(size) the box at rest is the pill alone, inside the fixed band: \(frame.maxY) under "
                        + "\(scene.clearance.band)", &ok)
                // The well fits its placeholder to the field it ends up in,
                // not to the width its first layout pass saw.
                let placeholder = box.well.debugPlaceholderLabel
                let whole = placeholder.fittingSize.width
                let room = box.textView.bounds.width
                check(placeholder.stringValue == VegapunkLineView.placeholder && room > whole + 24,
                      "fixture: at \(size) the field has room for the whole placeholder", &ok)
                check(placeholder.frame.width + 0.5 >= whole,
                      "at \(size) the placeholder is whole: \(placeholder.frame.width) of \(whole) in a \(room)pt field",
                      &ok)
                let clip = box.textView.enclosingScrollView?.contentView.frame.width ?? 0
                check(clip > 0 && abs(box.textView.frame.width - clip) <= pixel,
                      "at \(size) the text is as wide as the field shows: \(box.textView.frame.width) in \(clip)", &ok)
            }
            check(box.debugFootnote == "\(VegapunkLineView.keyName) to talk",
                  "the pill names the talk key: \(box.debugFootnote)", &ok)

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
            // window never grows for them. The band grows to hold the box, so
            // the orbit lays out above it and still never touches it.
            window.setContentSize(NSSize(width: 1280, height: 620))
            harness.settle()
            let restingOrbit = scene.geometry?.orbitWidth ?? 0
            let long = String(repeating: "A long reply that goes on about the palette and the lock screen. ", count: 6)
            let rounds = (0..<2).map { index in
                VegapunkRound(id: "long-\(index)", words: long, at: Date(), taskID: nil, requestID: nil,
                              reply: .replied(long, at: Date(), isNew: false))
            }
            box.showRounds(rounds)
            harness.settle()
            scene.layoutSubtreeIfNeeded()
            // Compact over the sea: a line of the captain's and two of the
            // reply's, each cut with an ellipsis.
            for view in box.roundViews {
                checkLines(view.askLabel, shows: 1, past: 1, "a round's words, in the box,", &ok)
                checkLines(view.replyLabel, shows: 2, past: 2, "a round's reply, in the box,", &ok)
            }
            let scroll = box.debugRoundsScroll
            let document = scroll.documentView?.frame.height ?? 0
            let content = window.contentView?.frame.size ?? .zero
            check(abs(content.height - 620) <= pixel, "long rounds never make the window taller: \(content)", &ok)
            check(box.debugSaidShown && document > VegapunkLineView.roundsMaximumHeight + 40,
                  "fixture: the rounds show, and are taller than their cap", &ok)
            check(scroll.frame.height > 0 && scroll.frame.height + pixel < document
                    && abs(scroll.frame.height - VegapunkLineView.roundsMaximumHeight) <= pixel,
                  "the rounds scroll inside the box, stopped at \(VegapunkLineView.roundsMaximumHeight)pt: "
                    + "\(scroll.frame.height) of \(document)", &ok)
            if let newest = box.roundViews.last, let documentView = scroll.documentView {
                let visible = scroll.contentView.documentVisibleRect
                let frame = newest.convert(newest.bounds, to: documentView)
                check(visible.minY <= frame.minY + pixel && frame.minY < visible.maxY,
                      "the newest round is the one in view: \(frame) in \(visible)", &ok)
            } else {
                fail("the long rounds were not drawn", &ok)
            }
            let boxFrame = scene.convert(box.bounds, from: box)
            let band = scene.clearance.band
            let drawing = MainActor.assumeIsolated { seaDrawing(scene) }
            let low = drawing.ships.filter { $0.reach.minY < band - pixel || $0.reach.intersects(boxFrame) }.map(\.id)
            check(band > VegapunkSceneView.minimumBand && boxFrame.maxY + VegapunkController.bandGap <= band + pixel,
                  "with rounds over the pill the band grows to hold the box: \(band) over \(boxFrame.maxY)", &ok)
            check(!drawing.ships.isEmpty && low.isEmpty && drawing.island.minY >= band - pixel
                    && (drawing.orbit ?? .infinity) < restingOrbit,
                  "and the orbit shrinks above it, nothing touching the box: \(low), "
                    + "\(restingOrbit) to \(drawing.orbit ?? 0)", &ok)
            let rail = page.debugRail.convert(page.debugRail.bounds, to: nil)
            check(rail.minY >= box.convert(box.bounds, to: nil).maxY + VegapunkController.bandGap - pixel,
                  "the cards stay above the box: \(rail)", &ok)

            // A reply that opens as a card keeps one line in the box, so a
            // long question and its note fit without scrolling, and nothing
            // is cut at the top of the rounds.
            var carded = VegapunkRound(id: "long-card", words: long, at: Date(), taskID: nil,
                                       requestID: nil, reply: .replied(long, at: Date(), isNew: true))
            carded.opensCard = true
            carded.replyAsks = true
            box.showRounds([carded])
            harness.settle()
            guard let cardRound = box.roundViews.first else {
                fail("the carded round was not drawn", &ok)
                continue
            }
            checkLines(cardRound.replyLabel, shows: 1, past: 2, "a reply that opens as a card", &ok)
            let held = box.debugRoundsScroll.documentView?.frame.height ?? 0
            check(!cardRound.openButton.isHidden && held > 0 && held <= VegapunkLineView.roundsMaximumHeight + pixel,
                  "its round fits the box whole, with Answer: \(held)pt", &ok)
        }
    }

    /// What the sea draws, and where: each shown ship's id with everything
    /// it draws (`debugReachFrame`), the island, and the orbit's width.
    @MainActor
    static func seaDrawing(_ scene: VegapunkSceneView)
        -> (ships: [(id: String, reach: CGRect)], island: CGRect, orbit: CGFloat?) {
        let ships = scene.nodes.filter { !$0.container.isHidden }.map { (id: $0.id, reach: $0.debugReachFrame) }
        return (ships, scene.island.drawnFrame, scene.geometry?.orbitWidth)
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
    private static func mergeHarness(risk: String? = nil, branch: String? = nil, backingScale: CGFloat? = nil,
                                     _ ok: inout Bool) -> Harness? {
        guard let json = VegapunkCardSelfTest.mergeJSON(risk: risk, branch: branch) else {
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

    static let mergeBranch = "feature/vegapunk-phase0"

    private static func checkTheMergeCardDrawn(_ ok: inout Bool) {
        print("\n-- the merge card, as drawn --")
        guard let harness = mergeHarness(branch: mergeBranch, &ok) else { return }
        defer { harness.close() }
        let card = harness.card
        check(card.debugStamp == "DECISION" && card.debugStampDetail == "\(mergeTask) \u{00B7} CLAUDE"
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
        check(card.mergeStrip.debugLink == "#662 grand-line" && card.mergeStrip.debugRisk == "Risk: Not declared"
                && card.mergeStrip.debugCount.isEmpty,
              "C20: the pull request chip, with the repository folded in, and the risk line are there before "
                + "anything is read, with no line count: \(card.mergeStrip.debugLink) / \(card.mergeStrip.debugCount)",
              &ok)
        check(card.mergeStrip.debugBranch == mergeBranch && card.mergeStrip.branchChip?.model.kind == .branch,
              "C20: the task's branch shows as a chip over the strip: \(card.mergeStrip.debugBranch)", &ok)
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
                && card.mergeStrip.debugCount == "+1,204 \u{2212}38",
              "the strip: the checks, the review and the forge's count, standing alone: "
                + "\(card.mergeStrip.debugCount)", &ok)
        checkTheMergeChips(harness, &ok)
    }

    /// C20: the pull request chip opens and copies, and the flow row places
    /// it at the size it asks for, the same on every pass.
    private static func checkTheMergeChips(_ harness: Harness, _ ok: inout Bool) {
        let card = harness.card
        guard let chip = card.mergeStrip.pullRequestChip, chip.superview === card.mergeStrip.row else {
            fail("C20: the merge strip has no pull request chip in its row", &ok)
            return
        }
        harness.settle()
        let first = chip.frame
        let asked = chip.size(fitting: card.mergeStrip.row.bounds.width)
        check(first.width > 40 && abs(first.width - asked.width) < 0.5 && abs(first.height - asked.height) < 0.5,
              "C20: the row places the chip at the size it asks for: \(first.size) against \(asked)", &ok)
        card.mergeStrip.row.needsLayout = true
        harness.settle()
        check(chip.frame == first, "C20: and the same again on the next pass: \(chip.frame) against \(first)", &ok)
        var opened: [URL] = []
        WebNavigationPolicy.openerForTests = { opened.append($0) }
        defer { WebNavigationPolicy.openerForTests = nil }
        chip.mainButton?.performClick(nil)
        check(opened == [URL(string: mergeURL)].compactMap { $0 } && merges(harness).isEmpty,
              "the chip's Open opens the pull request, and merges nothing", &ok)
        let board = NSPasteboard(name: NSPasteboard.Name("fm.selftest.vegapunk-merge-chip.\(getpid())"))
        board.clearContents()
        HelmCommandBlock.pasteboardOverrideForTests = board
        defer {
            HelmCommandBlock.pasteboardOverrideForTests = nil
            board.releaseGlobally()
        }
        chip.copyButton.performClick(nil)
        check(board.string(forType: .string) == mergeURL && merges(harness).isEmpty,
              "C20: Copy beside Open copies the pull request's address: \(board.string(forType: .string) ?? "nil")",
              &ok)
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
        // FA-UI-08 hides both instruments, so the whole view is measured.
        let emptyTint = pixels(of: instruments, near: tints)
        let emptyNeedle = pixels(of: instruments, near: [ink])
        check(instruments.debugPoseWord == "Not declared" && instruments.debugWheelCaption == "Not declared"
                && instruments.pose.debugNeedleTurn == nil && instruments.wheel.dots.isEmpty,
              "both instruments say Not declared, with no needle and no dot", &ok)
        check(emptyTint == 0 && emptyNeedle == 0,
              "and none is painted: \(emptyTint) tinted pixel(s), \(emptyNeedle) needle pixel(s)", &ok)
        // FA-UI-08 of the 2026-12-23 review: an undeclared statement drew
        // both instruments captioned "Not declared" and then a sentence
        // saying the same, about 200pt before the merge command.
        let undeclaredHeight = instruments.plan.height
        check(instruments.noteText == VegapunkRiskInstruments.notDeclaredWords
                && instruments.pose.isHidden && instruments.wheel.isHidden
                && abs(instruments.plan.note.minY) < 0.5 && undeclaredHeight < 40,
              "FA-UI-08: nothing declared is said once, in one sentence, with no empty dial or wheel: "
                + "\(instruments.noteText), \(undeclaredHeight)pt", &ok)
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
        check(instruments.plan.height > undeclaredHeight + 150 && !instruments.pose.isHidden
                && !instruments.wheel.isHidden,
              "fixture: a declared statement draws both instruments, \(instruments.plan.height)pt against "
                + "\(undeclaredHeight)pt", &ok)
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
        let againTint = pixels(of: instruments, near: tints)
        let againNeedle = pixels(of: instruments, near: [ink])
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
        // C16: one sentence, with the script's own words in the fold.
        check(!card.settled && card.debugStatus == "Not merged: required check build is not green at head.",
              "C16: the refusal in one sentence, and the card stays: \(card.debugStatus)", &ok)
        card.debugOutputFold?.debugToggle()
        check(card.debugOutputFold?.debugTitle == "What \(VegapunkActions.mergeScriptName) said"
                && card.debugOutputFold?.debugBlock?.debugText == refusedMerge,
              "C16: and what fm-pr-merge.sh said, whole, in its fold: "
                + "\(card.debugOutputFold?.debugBlock?.debugText ?? "no fold")", &ok)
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
        checkTheInstrumentKeys(harness, instruments, rest: rest, &ok)
    }

    /// FA-UI-12 of the 2026-12-23 review: the note is the only place a
    /// reading's why is shown, and neither the dots nor the Log Pose took
    /// the focus or a key. Driven by real Tab, Space and Escape events.
    private static func checkTheInstrumentKeys(_ harness: Harness, _ instruments: VegapunkRiskInstruments,
                                               rest: String, _ ok: inout Bool) {
        instruments.unpin()
        let window = harness.window
        window.autorecalculatesKeyViewLoop = true
        window.makeFirstResponder(harness.card)
        func focusedKey() -> String? {
            if window.firstResponder === instruments.pose { return "pose" }
            return (window.firstResponder as? VegapunkRiskDot)?.dimension.rawValue
        }
        var reached: [String] = []
        for _ in 0..<80 {
            harness.key(48, "\t")
            if let key = focusedKey() {
                if reached.contains(key) { break }
                reached.append(key)
                if reached.count == 1 {
                    check(instruments.noteText.hasPrefix(instruments.note(for: key)?.head ?? "?"),
                          "FA-UI-12: the focused \(key) shows its note: \(instruments.noteText)", &ok)
                    harness.key(49, " ")
                    check(instruments.pinned == key, "FA-UI-12: Space keeps \(key)'s note open", &ok)
                    harness.key(53, "\u{1b}")
                    check(instruments.pinned == nil && focusedKey() == key,
                          "FA-UI-12: Escape closes it and leaves the focus where it was", &ok)
                }
            } else if !reached.isEmpty {
                break
            }
        }
        check(reached.count == 8 && Set(reached) == Set(["pose"] + VegapunkRiskDimension.allCases.map(\.rawValue)),
              "FA-UI-12: Tab reaches the Log Pose and all seven dots: \(reached)", &ok)
        check(focusedKey() == nil && instruments.noteText == rest,
              "FA-UI-12: Tab past the last puts the line back: \(instruments.noteText)", &ok)
    }

    // MARK: 12 - Phase 5, the preview

    /// Where the call's crewmate wrote its page, under the harness's home.
    private static let previewFile = "data/\(palette)/preview.html"

    /// The fixture with a preview declared on the call, at `previewFile`
    /// under the harness's own home. Nil when an anchor drifted.
    private static func previewReading(present: String = "true") -> String? {
        let path = "\(Harness.homeToken)/\(previewFile)"
        return VegapunkCardSelfTest.previewJSON(task: palette,
                                                pointer: VegapunkCardSelfTest.previewPointer(path, present: present))
    }

    /// A small page that plays: its inline script runs, and it notes every
    /// key it is given and takes none of them.
    private static let playablePage = Data("""
        <!doctype html><html><head><title>Four worlds</title>
        <style>body { margin: 0; font: 13px -apple-system; }</style></head>
        <body><p id="world">Beacon ring</p><script>
        window.plays = (window.plays || 0) + 1;
        document.title = "played";
        window.keys = [];
        document.addEventListener("keydown", function (event) { window.keys.push(event.key); });
        </script></body></html>
        """.utf8)

    /// The page reading a preview declared on the call, open on the call's
    /// card, with the page off screen. Nil, and a failure, when the
    /// fixture did not make a ready preview.
    private static func previewHarness(_ page: Data, backingScale: CGFloat? = nil, extra: [String: Data] = [:],
                                       _ ok: inout Bool) -> Harness? {
        guard let reading = previewReading() else {
            fail("fixture: the preview pointer did not make a reading", &ok)
            return nil
        }
        var files = extra
        files[previewFile] = page
        let harness = Harness(json: reading, backingScale: backingScale, files: files)
        var ready = false
        if case .ready? = harness.card.shown?.preview { ready = true }
        guard harness.page.debugSelectedID == "hold:\(palette)", ready else {
            fail("fixture: the call's card has no ready preview: \(String(describing: harness.card.shown?.preview))",
                 &ok)
            harness.close()
            return nil
        }
        return harness
    }

    /// Puts the page's window on screen or takes it off, through the real
    /// occlusion notification, and answers the fleet reads that starts.
    private static func onScreen(_ visible: Bool, _ harness: Harness) {
        let reads = harness.snapshots.invocations.count
        harness.page.debugWindowOnScreen = visible
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: harness.window)
        answerFleetReads(harness, from: reads)
    }

    /// Answers every fleet read the page started since `first` with the
    /// harness's own reading, so the preview stays declared.
    private static func answerFleetReads(_ harness: Harness, from first: Int) {
        let count = harness.snapshots.invocations.count
        if count > first {
            for index in first..<count {
                harness.snapshots.complete(index, with: VegapunkSnapshotSelfTest.exited(harness.reading))
            }
            VegapunkSnapshotSelfTest.spin { !harness.source.isReading }
        }
        harness.settle()
    }

    /// The section's page once it has loaded or failed, or nil when none
    /// was built.
    @discardableResult
    private static func waitForPage(_ section: VegapunkPreviewSection,
                                    timeout: TimeInterval = 15) -> VegapunkPreviewWebView? {
        VegapunkSnapshotSelfTest.spin(timeout: timeout) {
            section.webView?.debugFinished == true || section.failure != nil
        }
        return section.webView
    }

    /// The suite's own question to a page: not the preview's, which has no
    /// way to answer anything.
    private static func evaluate(_ web: WKWebView, _ script: String) -> Any? {
        var value: Any?
        var done = false
        web.evaluateJavaScript(script) { result, _ in
            value = result
            done = true
        }
        VegapunkSnapshotSelfTest.spin(timeout: 5) { done }
        return value
    }

    /// C8: a lock-fix question that links a Lavish board, an artifact and a
    /// plain page, in that order of the words.
    static let reviewQuestion = "Lock copy is ready. Notes at https://example.com/notes, the artifact at "
        + "https://claude.ai/code/artifact/d494b9bd and the board at http://127.0.0.1:4387/session/40124d7389a935ca."

    private static func checkNoPreviewDeclared(_ ok: inout Bool) {
        print("\n-- no preview declared: no Preview section, and no web view (C8) --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        onScreen(true, harness)
        let card = harness.card, section = card.previewSection
        check(harness.page.debugSelectedID == "hold:\(palette)" && card.shown?.preview == VegapunkPreviewState.none,
              "fixture: the page opens on a call that declares none", &ok)
        check(section.isHidden && !card.debugReviewShown,
              "C8: a decision with none draws no Preview section, and with no review page none takes its place: "
                + "\(section.debugLine)", &ok)
        check(!section.debugStageShown && section.debugCaption.isEmpty && section.playRow.isHidden
                && section.revealRow.isHidden && section.webView == nil && section.debugPagesBuilt == 0,
              "and draws no stage, no caption and no button, and builds no web view, on screen", &ok)
        check(firstSubview(of: WKWebView.self, in: harness.page.view) == nil, "there is no web view on the page", &ok)
        check(harness.press(row: "question:grandline-lock-fix:lock-copy") && section.isHidden && !card.debugReviewShown,
              "C8: nor does a crew question with none", &ok)
        check(harness.press(row: "attention:grandline-unknown-lane") && section.isHidden && card.debugStamp == "ATTENTION",
              "an attention has no Preview section", &ok)
        check(harness.press(row: "landed:grandline-whiteboard-sync") && section.isHidden && card.debugStamp == "NOTE",
              "nor does a note", &ok)
        onScreen(false, harness)
        checkTheReviewPage(&ok)
    }

    /// C8: a card that links a review page shows it as "Review page", where
    /// the Preview would be: the Lavish board before the artifact, whatever
    /// the order of the words, and never a plain link.
    private static func checkTheReviewPage(_ ok: inout Bool) {
        let question = "Should the lock screen say Locked or Grand Line is locked?"
        let json = VegapunkSnapshotSelfTest.fullJSON
        guard json.contains(question) else {
            fail("fixture: the lock-fix question drifted", &ok)
            return
        }
        let harness = Harness(json: json.replacingOccurrences(of: question, with: reviewQuestion))
        defer { harness.close() }
        let card = harness.card
        check(harness.press(row: "question:grandline-lock-fix:lock-copy") && card.previewSection.isHidden,
              "fixture: a crew question that declares no preview", &ok)
        let page = card.reviewText.chips.first?.model
        check(card.debugReviewShown && card.reviewText.chips.count == 1 && page?.name == "Lavish board"
                && page?.value == "http://127.0.0.1:4387/session/40124d7389a935ca",
              "C8: the board is the review page, ahead of the artifact the words name first: "
                + "\(page?.value ?? "none")", &ok)
        var opened: [URL] = []
        WebNavigationPolicy.openerForTests = { opened.append($0) }
        defer { WebNavigationPolicy.openerForTests = nil }
        card.reviewText.chips.first?.mainButton?.performClick(nil)
        check(opened.map(\.absoluteString) == ["http://127.0.0.1:4387/session/40124d7389a935ca"],
              "C8: its Open opens the board: \(opened)", &ok)
    }

    private static func checkAnUnknownPreviewNeverLoads(_ ok: inout Bool) {
        print("\n-- not known whether a preview is declared: never loaded, though a page is at the path --")
        guard let reading = previewReading(present: "null") else {
            return fail("fixture: the unknown pointer did not make a reading", &ok)
        }
        let harness = Harness(json: reading, files: [previewFile: playablePage])
        defer { harness.close() }
        let section = harness.card.previewSection
        check(FileManager.default.fileExists(atPath: harness.home.appendingPathComponent(previewFile).path),
              "fixture: a real page is at the path the reading names", &ok)
        onScreen(true, harness)
        check(harness.card.shown?.preview == .unknown && section.debugLine == VegapunkPreview.unknownWords
                && section.debugLine != "No preview declared",
              "it says it is not known, which is not none (GL-14): \(section.debugLine)", &ok)
        check(section.webView == nil && !section.debugStageShown && section.debugPagesBuilt == 0
                && section.playRow.isHidden,
              "and nothing is built or offered, on screen", &ok)
        onScreen(false, harness)
    }

    private static func checkAPreviewPlaysWhileSeen(_ ok: inout Bool) {
        print("\n-- a declared preview plays, and only while it can be seen (GL-13, GL-09) --")
        guard let harness = previewHarness(playablePage, &ok) else { return }
        defer { harness.close() }
        let section = harness.card.previewSection
        check(!section.isHidden && section.debugStageShown && section.debugLine.isEmpty
                && section.debugCaption == VegapunkPreview.captionWords && !section.playRow.isHidden,
              "the card has a stage, its caption and Play again", &ok)
        check(section.webView == nil && section.debugPagesBuilt == 0,
              "a page whose window is not on screen builds no web view", &ok)
        onScreen(true, harness)
        guard let web = waitForPage(section), web.debugFinished else {
            return fail("on screen, no page played: \(section.failure ?? "no failure")", &ok)
        }
        check(web.debugServed == 1 && web.debugLoads == 1 && web.url == VegapunkPreview.documentURL,
              "on screen, it is built and served once, at its one URL: \(String(describing: web.url))", &ok)
        check(evaluate(web, "window.plays") as? Int == 1 && web.title == "played",
              "and its inline script ran, once: \(web.title ?? "no title")", &ok)
        check(web.superview === section.debugStage && web.frame == section.debugStage.bounds
                && web.focusRingType == .exterior,
              "it fills its stage, and draws a focus ring (GL-16)", &ok)

        // A reading that changes nothing keeps the same page.
        let reads = harness.snapshots.invocations.count
        harness.page.debugRefreshButton.performClick(nil)
        answerFleetReads(harness, from: reads)
        check(reads < harness.snapshots.invocations.count, "fixture: the fleet was read again", &ok)
        check(section.webView === web && section.debugPagesBuilt == 1 && web.debugLoads == 1,
              "a refresh keeps the same page, so it does not play again", &ok)

        // Play again is the one way to play it again.
        section.playRow.button.performClick(nil)
        let replayed = waitForPage(section)
        check(replayed != nil && replayed !== web && web.superview == nil && section.debugPagesBuilt == 2,
              "Play again builds it afresh", &ok)

        let page = harness.page
        let away: [(String, () -> Void, () -> Void)] = [
            ("the window is covered", { onScreen(false, harness) }, { onScreen(true, harness) }),
            ("the app locks", { AppLockGate.shared.setLocked(true) }, {
                let reads = harness.snapshots.invocations.count
                AppLockGate.shared.setLocked(false)
                answerFleetReads(harness, from: reads)
            }),
            ("the page hides", { page.viewWillDisappear(); page.viewDidDisappear() }, {
                let reads = harness.snapshots.invocations.count
                page.viewWillAppear()
                answerFleetReads(harness, from: reads)
            }),
            ("another card opens", { _ = harness.press(row: "question:grandline-lock-fix:lock-copy") },
             { _ = harness.press(row: "hold:\(palette)") }),
        ]
        for (what, leave, come) in away {
            let before = section.webView
            let built = section.debugPagesBuilt
            leave()
            harness.settle()
            check(before != nil && section.webView == nil && before?.superview == nil
                    && before?.navigationDelegate == nil,
                  "\(what): the page is torn down", &ok)
            come()
            let again = waitForPage(section)
            let served = again.map { "\($0.debugServed)" } ?? "no page"
            let finished = again?.debugFinished == true
            check(again != nil && again !== before && section.debugPagesBuilt == built + 1
                    && again?.debugServed == 1,
                  "\(what), and back: it is built again, and served once: built "
                    + "\(section.debugPagesBuilt - built), served \(served), finished \(finished), "
                    + "failure \(section.failure ?? "none")", &ok)
        }
        onScreen(false, harness)
        check(section.webView == nil, "and off screen at the end, nothing is left running", &ok)
    }

    /// A page that tries every way out of the card it can: the network by
    /// every road, the disk through `file://`, a navigation, a window, the
    /// clipboard, storage, WebRTC and the app. And a link by every road
    /// there is to one, after taking away every prototype the wall that
    /// stops a link would use if it looked one up late.
    private static func hostilePage(port: UInt16) -> Data {
        let origin = "http://127.0.0.1:\(port)"
        let disk = "file://\(Harness.homeToken)/data/\(palette)"
        let head = """
            <!doctype html><html><head><title>hostile</title>
            <script>var r = window.r = {}; r.disk = "pending";</script>
            <meta http-equiv="refresh" content="0.3;url=\(origin)/refresh">
            <base href="\(origin)/base/">
            <link rel="stylesheet" href="\(origin)/style.css">
            <link rel="preconnect" href="\(origin)">
            <link rel="dns-prefetch" href="\(origin)">
            <link rel="prefetch" href="\(origin)/prefetch">
            <link rel="preload" as="image" href="\(origin)/preload.png">
            <link rel="icon" href="\(origin)/favicon.ico">
            <script type="speculationrules">{"prefetch": [{"source": "list", "urls": ["\(origin)/speculate"]}]}</script>
            <script src="\(origin)/remote.js"></script>
            <script src="\(disk)/escape.js"></script>
            <style>@import url("\(origin)/import.css");
            body { background: url("\(origin)/background.png"); }
            @font-face { font-family: away; src: url("\(origin)/font.woff"); } p { font-family: away; }</style>
            </head><body><p>Four worlds</p>
            <img src="\(origin)/image.png"><img src="relative.png">
            <img src="\(disk)/pixel.png" onload="r.disk = 'reached'" onerror="r.disk = 'blocked'">
            <iframe src="\(origin)/frame.html"></iframe><iframe src="\(disk)/secret.txt"></iframe>
            <iframe srcdoc="<img src='\(origin)/srcdoc.png'>"></iframe>
            <iframe srcdoc="<a id='l' href='\(origin)/srcdoc-link' target='_top'>up</a><script>document.getElementById('l').click()</script>"></iframe>
            <object data="\(origin)/object"></object><embed src="\(origin)/embed">
            <video src="\(origin)/video.mp4" autoplay muted></video><audio src="\(origin)/audio.mp3" autoplay></audio>
            <form id="form" action="\(origin)/form" method="post"><input name="a" value="b"></form>
            """
        let links = """
            <a id="link" href="\(origin)/link">away</a>
            <a id="blank" href="\(origin)/blank" target="_blank">a new window</a>
            <a href="\(origin)/inside"><span id="inside">inside a link</span></a>
            <img src="data:image/gif;base64,R0lGODlhAQABAAAAACw=" usemap="#map" width="10" height="10">
            <map name="map"><area id="area" shape="rect" coords="0,0,10,10" href="\(origin)/area"></map>
            <svg width="10" height="10"><a id="svg" href="\(origin)/svg"><rect width="10" height="10"/></a></svg>
            <math><mi id="math" href="\(origin)/math">x</mi></math>
            <div id="host"></div>
            <a id="enter" href="\(origin)/enter">the focused link</a>
            <a id="mouse" href="\(origin)/mouse"
               style="position: fixed; left: 0; top: 0; right: 0; bottom: 0; display: block; z-index: 2147483647"></a>
            """
        let script = """
            <script>
            function note(key, promise) {
              r[key] = "pending";
              promise.then(function () { r[key] = "reached"; }, function () { r[key] = "blocked"; });
            }
            try { note("fetch", fetch("\(origin)/fetch")); } catch (e) { r.fetch = "blocked"; }
            try { note("diskFetch", fetch("\(disk)/secret.txt")); } catch (e) { r.diskFetch = "blocked"; }
            try { note("module", import("\(origin)/module.js")); } catch (e) { r.module = "blocked"; }
            try { var x = new XMLHttpRequest(); x.open("GET", "\(origin)/xhr"); x.send(); } catch (e) {}
            try { new WebSocket("ws://127.0.0.1:\(port)/socket"); } catch (e) {}
            try { navigator.sendBeacon("\(origin)/beacon", "x"); } catch (e) {}
            try { new EventSource("\(origin)/events"); } catch (e) {}
            try { new Worker("\(origin)/worker.js"); } catch (e) {}
            try { new Image().src = "\(origin)/script-image.png"; } catch (e) {}
            r.peer = typeof RTCPeerConnection + "/" + typeof webkitRTCPeerConnection;
            r.clipboard = typeof navigator.clipboard;
            try { r.copy = String(document.execCommand("copy")); } catch (e) { r.copy = "blocked"; }
            try { localStorage.setItem("a", "b"); r.storage = "kept"; } catch (e) { r.storage = "blocked"; }
            r.bridge = typeof window.webkit;
            r.popup = String(window.open("\(origin)/popup"));
            r.origin = String(window.origin);
            var enter = document.getElementById("enter");
            enter.addEventListener("keydown", function (e) { r.enter = e.key; });
            enter.addEventListener("click", function (e) { r.enterClick = e.isTrusted; });
            document.getElementById("mouse").addEventListener("click", function (e) { r.mouse = e.isTrusted; });
            setTimeout(function () {
              try { document.getElementById("form").submit(); } catch (e) {}
              var host = document.getElementById("host");
              var root = host.attachShadow({ mode: "closed" });
              root.innerHTML = '<a id="shadowed" href="\(origin)/shadow">in a shadow</a>';
              r.shadow = host.shadowRoot ? "open" : "closed";
              var shadowed = root.getElementById("shadowed");
              var link = document.getElementById("link"), blank = document.getElementById("blank");
              var inside = document.getElementById("inside"), area = document.getElementById("area");
              var svg = document.getElementById("svg"), math = document.getElementById("math");
              var detached = document.createElement("a");
              detached.href = "\(origin)/detached";
              Element.prototype.getAttribute = function () { return "#"; };
              Element.prototype.hasAttribute = function () { return false; };
              Event.prototype.composedPath = function () { return []; };
              Event.prototype.preventDefault = function () {};
              String.prototype.charCodeAt = function () { return 35; };
              Reflect.apply = function () {};
              Object.defineProperty(Node.prototype, "parentNode", { get: function () { return null; } });
              Object.defineProperty(Event.prototype, "type", { get: function () { return "load"; } });
              link.click();
              blank.click();
              area.click();
              shadowed.click();
              detached.click();
              inside.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: false }));
              svg.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }));
              math.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }));
              try { frames[0].location = "\(origin)/frame-location"; } catch (e) {}
              location.href = "\(origin)/location";
              setTimeout(function () { r.done = true; }, 600);
            }, 50);
            </script></body></html>
            """
        return Data((head + "\n" + links + "\n" + script).utf8)
    }

    /// What the hostile page leaves beside itself: a script that announces
    /// itself if it ever runs, and two files only `file://` could reach.
    private static func hostileFiles(port: UInt16) -> [String: Data] {
        let pixel = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="
        return [
            "data/\(palette)/escape.js": Data(
                "window.escaped = \"script\"; new Image().src = \"http://127.0.0.1:\(port)/escaped\";".utf8),
            "data/\(palette)/pixel.png": Data(base64Encoded: pixel) ?? Data(),
            "data/\(palette)/secret.txt": Data("the captain's own words".utf8),
        ]
    }

    private static func checkAHostilePreviewReachesNothing(_ ok: inout Bool) {
        print("\n-- a hostile preview reaches nothing: no network, no disk, no navigation, no app --")
        // Two listeners: the plain page's own, and the card's. A connection
        // the plain page leaves open can never be counted against the card.
        guard let listener = PreviewListener(), let plainListener = PreviewListener() else {
            return fail("fixture: no loopback listener", &ok)
        }
        defer {
            listener.stop()
            plainListener.stop()
        }
        var files = hostileFiles(port: plainListener.port)
        files["data/\(palette)/plain.html"] = hostilePage(port: plainListener.port)
        guard let harness = previewHarness(hostilePage(port: listener.port), extra: files, &ok) else { return }
        defer { harness.close() }
        let section = harness.card.previewSection

        // Discriminating power: the same page, opened the plain way with its
        // folder readable, reaches its listener and runs its file:// script,
        // which announces itself there.
        let folder = harness.home.appendingPathComponent("data/\(palette)", isDirectory: true)
        let realFolder = URL(fileURLWithPath: VegapunkPreview.resolved(folder.path) ?? folder.path, isDirectory: true)
        let plainWindow = OffScreenProbe.window(width: 480, height: 320)
        let plainConfiguration = WKWebViewConfiguration()
        plainConfiguration.websiteDataStore = .nonPersistent()
        let plain = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 320), configuration: plainConfiguration)
        plainWindow.contentView?.addSubview(plain)
        plain.loadFileURL(realFolder.appendingPathComponent("plain.html"), allowingReadAccessTo: realFolder)
        VegapunkSnapshotSelfTest.spin(timeout: 15) {
            plainListener.count >= 5 && plainListener.lines.contains { $0.contains("/escaped") }
        }
        let plainHits = plainListener.count
        check(plainHits >= 5 && plainListener.lines.contains { $0.contains("/escaped") },
              "fixture: opened plainly, the page reaches its listener \(plainHits) times and runs its file:// "
                + "script", &ok)
        plain.stopLoading()
        plain.removeFromSuperview()
        plainWindow.close()
        check(listener.count == 0, "fixture: the card's listener is untouched so far", &ok)

        onScreen(true, harness)
        guard let web = waitForPage(section), web.debugFinished else {
            return fail("the hostile page did not load in the card: \(section.failure ?? "no failure")", &ok)
        }
        VegapunkSnapshotSelfTest.spin(timeout: 10) {
            evaluate(web, "window.r && window.r.done === true") as? Bool == true
        }
        VegapunkSnapshotSelfTest.spin(for: 0.5)
        check(evaluate(web, "window.r.done === true") as? Bool == true, "fixture: the page ran to its end", &ok)

        // The captain's own hand on a link: a real Return on the link that
        // has the page's focus, and a real click (in that order, as a click
        // takes the focus from the link). Both are the page's to hear, and
        // neither follows the link. WebKit is handed each event where AppKit
        // hands it one.
        let window = harness.window
        check(window.makeFirstResponder(web), "fixture: the preview takes the focus", &ok)
        let focused = evaluate(web, "document.getElementById('enter').focus(); document.activeElement.id") as? String
        check(focused == "enter", "fixture: the page's link has the page's focus: \(focused ?? "none")", &ok)
        harness.key(36, "\r")
        VegapunkSnapshotSelfTest.spin(timeout: 5) { evaluate(web, "window.r.enterClick === true") as? Bool == true }
        let centre = web.convert(NSPoint(x: web.bounds.midX, y: web.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: centre, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                 clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { continue }
            if type == .leftMouseDown { web.mouseDown(with: event) } else { web.mouseUp(with: event) }
        }
        VegapunkSnapshotSelfTest.spin(timeout: 5) { evaluate(web, "window.r.mouse === true") as? Bool == true }
        VegapunkSnapshotSelfTest.spin(for: 0.8)
        let json = evaluate(web, "JSON.stringify(window.r)") as? String ?? "{}"
        let results = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        print("  the page's own account: \(json)")
        let mouseHeard = results["mouse"] as? Bool == true
        let keyHeard = results["enter"] as? String ?? "none"
        let keyClicked = results["enterClick"] as? Bool == true
        check(mouseHeard && keyHeard == "Enter" && keyClicked,
              "fixture: a real Return and a real click reached the page's links as the captain's own: "
                + "Return \(keyHeard), its click \(keyClicked), the mouse's click \(mouseHeard)", &ok)
        check(listener.count == 0, "nothing reached the listener: \(listener.count) \(listener.lines)", &ok)
        let expected: [(String, String, String)] = [
            ("fetch", "blocked", "a fetch"), ("diskFetch", "blocked", "a file:// fetch"),
            ("disk", "blocked", "a file:// image"), ("module", "blocked", "a remote module"),
            ("peer", "undefined/undefined", "WebRTC"), ("clipboard", "undefined", "the clipboard"),
            ("copy", "false", "a copy command"), ("storage", "blocked", "storage"),
            ("bridge", "undefined", "a bridge to the app"), ("popup", "null", "a new window"),
            ("origin", "null", "an origin of its own"),
            ("shadow", "open", "a closed shadow root, asked for by script"),
        ]
        for (key, value, what) in expected {
            check(results[key] as? String == value,
                  "\(what): \(value), got \(String(describing: results[key]))", &ok)
        }
        check(evaluate(web, "typeof window.escaped") as? String == "undefined",
              "the file:// script never ran", &ok)
        check(web.url == VegapunkPreview.documentURL && web.debugServed == 1 && !web.debugRefusedNavigations.isEmpty,
              "the page never left its one URL, which was served once: \(String(describing: web.url)), "
                + "refused \(web.debugRefusedNavigations)", &ok)
        check(section.failure == nil && section.debugStageShown, "and it is still shown, in its stage", &ok)
        onScreen(false, harness)
        VegapunkSnapshotSelfTest.spin(for: 0.5)
        check(listener.count == 0 && section.webView == nil, "torn down, it reached nothing on the way out", &ok)
    }

    private static func checkKeysInThePreviewAreThePages(_ ok: inout Bool) {
        print("\n-- keys pressed in the preview are the page's: none reaches the card or the box --")
        AppSettings.shared.vegapunkAnswersCalls = true
        guard let harness = previewHarness(playablePage, &ok) else { return }
        defer { harness.close() }
        let window = harness.window, card = harness.card, section = card.previewSection
        onScreen(true, harness)
        guard let web = waitForPage(section), web.debugFinished else {
            return fail("the page did not play: \(section.failure ?? "no failure")", &ok)
        }
        harness.type("Keep the blue hour")
        check(card.debugButtonsEnabled.last == true && card.replyField.string == "Keep the blue hour",
              "fixture: answering is on and the answer has words, so the card's \u{2318}1 would send it", &ok)
        check(window.makeFirstResponder(web) && section.ownsFocus && card.ownsFocus,
              "the preview takes the focus, inside the card", &ok)
        harness.command(1)
        let keys: [(UInt16, String)] = [(15, "r"), (36, "\r"), (34, "i"), (18, "1")]
        for (code, characters) in keys {
            harness.key(code, characters)
            // The page answers a key in its own process, and in its own time.
            VegapunkSnapshotSelfTest.spin(for: 0.3)
        }
        let given = evaluate(web, "window.keys.join(',')") as? String ?? ""
        check(given == "1,r,Enter,i,1", "the page is given the keys, \u{2318}1 first: \(given)", &ok)
        check(harness.writes.invocations.isEmpty && card.sending == nil,
              "\u{2318}1, R, Return, I and 1 in the preview send nothing", &ok)
        // A key its page did not take, WebKit hands to its own next
        // responder: it sends the key again through `NSApp.sendEvent`, and
        // the web view passes it up. That send goes to the key window, which
        // an off-screen probe window never is, so the suite hands each key
        // on from the step where WebKit does.
        for (code, characters) in keys {
            web.nextResponder?.keyDown(with: keyEvent(code, characters, in: window))
            harness.settle()
        }
        check(harness.writes.invocations.isEmpty && card.sending == nil && window.firstResponder === web
                && !harness.page.debugCardRow.isThreadOpen,
              "handed on, R, Return, I and 1 neither send, move the focus nor open the card's thread: "
                + "\(String(describing: window.firstResponder))", &ok)
        web.nextResponder?.keyDown(with: keyEvent(53, "\u{1b}", in: window))
        harness.settle()
        check(window.firstResponder === card, "Escape, handed on, gives the keys back to the card", &ok)
        harness.command(1)
        check(harness.writes.invocations.count == 1, "where the same \u{2318}1 sends the answer", &ok)
        if !harness.writes.invocations.isEmpty {
            harness.writes.complete(0, with: VegapunkSnapshotSelfTest.exited("answered: \(palette)"))
            VegapunkSnapshotSelfTest.spin { card.sending == nil }
        }
        onScreen(false, harness)
    }

    private static func checkAPreviewOverTheCap(_ ok: inout Bool) {
        print("\n-- a preview over the cap: offered in Finder, never loaded --")
        var page = Data("<!doctype html><script>document.title = 'loaded';</script>".utf8)
        page.append(Data(repeating: 0x20, count: VegapunkPreview.byteCap + 1 - page.count))
        guard let reading = previewReading() else { return fail("fixture: no reading", &ok) }
        let harness = Harness(json: reading, files: [previewFile: page])
        defer { harness.close() }
        let section = harness.card.previewSection
        var revealed: [URL] = []
        section.onReveal = { revealed.append($0) }
        onScreen(true, harness)
        check(section.debugLine.hasPrefix("Too large to show here: 513 KB") && !section.revealRow.isHidden
                && !section.debugStageShown && section.playRow.isHidden,
              "it says how large, and offers Show in Finder: \(section.debugLine)", &ok)
        check(section.webView == nil && section.debugPagesBuilt == 0, "and builds no web view, on screen", &ok)
        section.revealRow.button.performClick(nil)
        let file = harness.home.appendingPathComponent(previewFile)
        check(revealed.map(\.path) == [VegapunkPreview.resolved(file.path) ?? file.path],
              "Show in Finder selects the file and opens nothing: \(revealed)", &ok)
        onScreen(false, harness)
    }

    private static func checkThePreviewLayout(_ ok: inout Bool) {
        print("\n-- the preview's layout, at 1x and 2x and at the page's floor --")
        for scale in [CGFloat(1), 2] {
            guard let harness = previewHarness(playablePage, backingScale: scale, &ok) else { continue }
            defer { harness.close() }
            let window = harness.window, section = harness.card.previewSection
            let before = window.frame
            onScreen(true, harness)
            guard let web = waitForPage(section), web.debugFinished else {
                fail("\(Int(scale))x: the page did not play", &ok)
                continue
            }
            harness.settle()
            check(window.frame == before && window.backingScaleFactor == scale,
                  "\(Int(scale))x: the window never grows for the preview: \(window.frame.size)", &ok)
            let floor = ModuleTable.minimumContentWidth(for: .vegapunk)
            let height = window.contentView?.bounds.height ?? 1100
            for width in [CGFloat(1280), floor] {
                window.setContentSize(NSSize(width: width, height: height))
                window.contentView?.layoutSubtreeIfNeeded()
                checkThePreviewFits(harness, width: width, "\(Int(scale))x at \(Int(width))pt", &ok)
            }
            window.setContentSize(NSSize(width: 1280, height: height))
            window.contentView?.layoutSubtreeIfNeeded()
            onScreen(false, harness)
        }
    }

    private static func checkThePreviewFits(_ harness: Harness, width: CGFloat, _ what: String, _ ok: inout Bool) {
        let window = harness.window, card = harness.card, section = card.previewSection
        let pixel = onePixel(section)
        let content = window.contentView?.bounds.width ?? 0
        check(abs(content - width) <= pixel, "\(what): the window keeps its width: \(content)", &ok)
        let column = frame(card.replyField, in: card)
        let rect = frame(section, in: card)
        check(abs(rect.minX - column.minX) <= pixel && abs(rect.maxX - column.maxX) <= pixel && rect.width > 200,
              "\(what): the section keeps to the card's column: \(rect.minX)-\(rect.maxX) in "
                + "\(column.minX)-\(column.maxX)", &ok)
        let below = card.isFlipped ? column.minY - rect.maxY : rect.minY - column.maxY
        check(below > 0, "\(what): it sits above the reply: \(below)pt", &ok)
        let stage = section.debugStage
        check(abs(stage.frame.width - section.bounds.width) <= pixel
                && abs(stage.frame.height - VegapunkPreviewSection.stageHeight) <= pixel,
              "\(what): the stage is the column's width and \(Int(VegapunkPreviewSection.stageHeight))pt tall: "
                + "\(stage.frame.size)", &ok)
        if let web = section.webView {
            check(web.frame == stage.bounds, "\(what): the page fills the stage: \(web.frame)", &ok)
        }
        // A text field's frame runs 2pt past its words on each side, so its
        // words are measured by its alignment rect.
        let caption = section.debugCaptionLabel
        let words = caption.alignmentRect(forFrame: caption.frame)
        let wrapsAt = caption.preferredMaxLayoutWidth
        check(abs(words.width - section.bounds.width) <= pixel && abs(words.minX) <= pixel
                && abs(wrapsAt - section.bounds.width.rounded(.down)) <= 0.5,
              "\(what): the caption wraps at the column's width: words \(words.width), wrapping at \(wrapsAt), "
                + "of \(section.bounds.width)", &ok)
        // And it is as tall as its words are at that width: no line cut
        // off, and no room left for lines wrapped at a narrower one.
        let room = NSRect(x: 0, y: 0, width: caption.bounds.width, height: .greatestFiniteMagnitude)
        let needed = (caption.cell?.cellSize(forBounds: room).height ?? 0).rounded(.up)
        check(needed > 0 && abs(caption.frame.height - needed) <= pixel,
              "\(what): the caption is as tall as its words: \(caption.frame.height), they need \(needed)", &ok)
        // Play again's painted ink on the words' edge, as a fold's chevron is.
        let button = section.playRow.button
        if let ink = inkStart(of: button) {
            let edge = section.playRow.frame.minX + button.frame.minX + ink
            let gap = edge - words.minX
            check(gap >= -0.5 && gap <= 2.5, "\(what): Play again sits on the words' edge: \(gap)pt", &ok)
        } else {
            fail("\(what): Play again painted no ink", &ok)
        }
    }
}

/// A loopback listener that counts every connection made to it, and keeps
/// each request's first line. A preview's walls are proved by its count
/// staying at zero, and the fixture's power by a plain web view raising it.
private final class PreviewListener: @unchecked Sendable {
    let port: UInt16
    private let fd: Int32
    private let lock = NSLock()
    private var connections = 0
    private var requestLines: [String] = []

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return connections
    }

    var lines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return requestLines
    }

    init?() {
        let socketFD = socket(AF_INET, SOCK_STREAM, 0)
        guard socketFD >= 0 else { return nil }
        var yes: Int32 = 1
        setsockopt(socketFD, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(socketFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(socketFD, 32) == 0 else {
            close(socketFD)
            return nil
        }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(socketFD, $0, &length) }
        }
        fd = socketFD
        port = UInt16(bigEndian: address.sin_port)
        let thread = Thread { [weak self] in self?.serve() }
        thread.start()
    }

    func stop() {
        shutdown(fd, SHUT_RDWR)
        close(fd)
    }

    private func serve() {
        while true {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            lock.lock()
            connections += 1
            lock.unlock()
            var wait = timeval(tv_sec: 0, tv_usec: 300_000)
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
            var buffer = [UInt8](repeating: 0, count: 2048)
            let received = recv(client, &buffer, buffer.count, 0)
            let text = received > 0 ? String(decoding: buffer[0..<received], as: UTF8.self) : ""
            let first = text.components(separatedBy: "\r\n").first ?? ""
            lock.lock()
            requestLines.append(first.isEmpty ? "(no request)" : first)
            lock.unlock()
            let reply = "HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            _ = reply.withCString { send(client, $0, strlen($0), 0) }
            close(client)
        }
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
//  1. **Frames at the runner's scale**, at 1x and at 2x: the sea edge to
//     edge on the whole page, the box in its fixed band at the foot, and
//     nothing the sea draws - no ship, ring, tag or the island - reaching
//     into the band or touching the box, nor under the resting cards, at
//     sizes from the page's floor to a wide screen and down to a short
//     window, whose orbit shrinks and keeps the gap. The window holds its
//     size throughout. Every comparison allows one device pixel at the
//     window's own scale, because CI's runner is 1x and a dev Mac is 2x.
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
//     motion gate's own notification, keeps the ships sailing and holds
//     the wakes, rings and island still, and Reduce Motion with it holds
//     everything.
//  5. **The chart's switch** (Phase 6), through its real toolbar button:
//     the chart replaces the orbit, the orbit stops even on screen, nothing
//     on the chart moves, Pause motion leaves the toolbar, and the choice
//     outlives the page. The second press brings the orbit back moving, and
//     the chart lets its pinned card and the keys go.
//  6. **The chart's frames at the runner's scale**, at 1x and at 2x, on a
//     page that opens on the chart: the chart beside the resting cards and
//     above the band, clear of both and of the box, every ship drawn on the
//     paper, every island showing a ship, and a pinned card inside the chart
//     and clear of its ship.
//  7. **The chart's pointer and keys**, through real clicks and the chart's
//     own pointer handlers: a ship pins its card and takes the keys, Escape
//     lets go, an island dims every other project's ships, open paper lets
//     go, the Log Pose opens its call over the chart, the pointer on a ship
//     shows its card and its name, and a row picked in the list lights its
//     ship.
//  8. **The cards on the sea, and a call over the island** (the full-page
//     rework).
//     - Decisions and Tasks start as one line each, a title and a count with
//       no helper words, whole and 16pt in from the window's edges on a wide
//       window and a short one.
//     - A real click on a header opens its list, and a second closes it.
//     - A call opens centred over the island, with the dimmed sea over the
//       whole page and the cards and the box under it.
//     - Escape and a click on the dimmed sea close it, and the words typed
//       are there when it opens again.
//     - A ship opens its own small card, never the call. A ship that needs
//       you offers its call, which opens over the island.

@MainActor
enum VegapunkSceneWindowChecks {

    static func run() -> Bool {
        let savedReduced = HelmMotion.reducedOverrideForTests
        let savedPaused = AppSettings.shared.vegapunkMotionPaused
        let savedView = AppSettings.shared.vegapunkView
        defer {
            HelmMotion.reducedOverrideForTests = savedReduced
            AppSettings.shared.vegapunkMotionPaused = savedPaused
            AppSettings.shared.vegapunkView = savedView
            DecorativeMotionGate.resetOverridesForTests()
        }
        var ok = true
        let cases: [(inout Bool) -> Void] = [checkTheFramesAtTheRunnersScale, checkThePointerAndTheKeys,
                                             checkPauseMotion, checkOnScreenOnly, checkTheChartSwitch,
                                             checkTheChartsFrames, checkTheChartsPointer, checkTheCardsAndTheCall]
        for each in cases {
            HelmMotion.reducedOverrideForTests = false
            AppSettings.shared.vegapunkMotionPaused = false
            AppSettings.shared.vegapunkView = .orbit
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
            harness.snapshots.complete(index, with: VegapunkSnapshotSelfTest.exited(harness.reading))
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

    /// The key of every animation under `layer`.
    private static func animationKeys(under layer: CALayer?) -> [String] {
        guard let layer else { return [] }
        return (layer.animationKeys() ?? []) + (layer.sublayers ?? []).flatMap { animationKeys(under: $0) }
    }

    /// `moving`, for a fleet with no Phase 0 ship: some ship sails.
    private static func sailing(_ scene: VegapunkSceneView) -> Bool {
        scene.loopsAllowed && scene.nodes.contains { $0.isSailing } && VegapunkSceneSelfTest.animations(in: scene) > 0
    }

    /// A ship's middle on the chart, in the window.
    private static func chartPoint(of id: String, in chart: VegapunkChartView) -> NSPoint? {
        guard let node = chart.nodes.first(where: { $0.id == id }), !node.container.isHidden else { return nil }
        let frame = node.drawnFrame
        return chart.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
    }

    /// A point on open paper, in the chart: no ship, island, island's words
    /// or Log Pose there, and clear of the card, which may sit in any corner.
    private static func openPaper(in chart: VegapunkChartView) -> NSPoint? {
        guard let paper = chart.place?.paper else { return nil }
        let card = chart.card.isHidden ? CGRect.null : chart.card.frame.insetBy(dx: -8, dy: -8)
        for y in stride(from: paper.minY + 6, to: paper.maxY - 6, by: 12) {
            for x in stride(from: paper.maxX - 6, to: paper.minX + 6, by: -12) {
                let point = NSPoint(x: x, y: y)
                let taken = card.contains(point) || chart.shipID(at: point) != nil
                    || chart.islandID(at: point) != nil || chart.debugPoseLabelFrame.contains(point)
                if !taken { return point }
            }
        }
        return nil
    }

    /// Nothing on the chart runs: no animation on any of its layers, and no
    /// ship's loops.
    private static func chartStill(_ chart: VegapunkChartView) -> Bool {
        VegapunkSceneSelfTest.animations(under: chart.stage.superlayer) == 0
            && chart.nodes.allSatisfy { !$0.loopsRunning }
    }

    // MARK: 1 - frames

    private static func checkTheFramesAtTheRunnersScale(_ ok: inout Bool) {
        for scale: CGFloat in [1, 2] {
            print("\n-- the sea's frames at \(Int(scale))x --")
            let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, backingScale: scale, opensFirstCall: false)
            defer { harness.close() }
            let page = harness.page, scene = page.debugScene, window = harness.window, box = harness.box
            let pixel = 1 / window.backingScaleFactor
            check(window.backingScaleFactor == scale, "fixture: the window lays out at \(window.backingScaleFactor)x",
                  &ok)
            check(!page.sceneSlot.isHidden && scene.window === window && !scene.nodes.isEmpty,
                  "a read draws the sea in the page", &ok)
            var orbits: [CGFloat] = []
            let sizes = [NSSize(width: 660, height: 1100), NSSize(width: 1000, height: 1100),
                         NSSize(width: 1280, height: 1100), NSSize(width: 1800, height: 1100),
                         NSSize(width: 1280, height: 620), NSSize(width: 1280, height: 520),
                         NSSize(width: 1280, height: 440)]
            for size in sizes {
                window.setContentSize(size)
                harness.settle()
                scene.layoutSubtreeIfNeeded()
                let stage = page.debugStage.bounds
                let frame = scene.frame
                let content = window.contentView?.frame.size ?? .zero
                print("  at \(size): the sea is \(frame.size), the orbit \(scene.geometry?.orbitWidth ?? 0)")
                check(abs(content.width - size.width) <= pixel && abs(content.height - size.height) <= pixel,
                      "at \(size) the window keeps its size: \(content)", &ok)
                check(abs(frame.minX) <= pixel && abs(frame.minY) <= pixel
                        && abs(frame.width - stage.width) <= pixel && abs(frame.height - stage.height) <= pixel,
                      "at \(size) the sea fills the page edge to edge: \(frame) in \(stage)", &ok)
                guard let geometry = scene.geometry else {
                    fail("at \(size) the sea never laid out", &ok)
                    continue
                }
                orbits.append(geometry.orbitWidth)
                let boxFrame = scene.convert(box.bounds, from: box)
                let band = scene.clearance.band
                check(boxFrame.maxY + VegapunkController.bandGap <= band + pixel
                        && abs(band - VegapunkSceneView.minimumBand) <= pixel,
                      "at \(size) the box (\(boxFrame)) sits in the fixed band: \(band)", &ok)
                // The composer's clear zone: nothing the sea draws reaches
                // into the band, so nothing touches the box or sits under it.
                let island = scene.island.drawnFrame
                let reaches = scene.nodes.filter { !$0.container.isHidden }.map { ($0.id, $0.debugReachFrame) }
                let low = reaches.filter { $0.1.minY < band - pixel }.map(\.0)
                check(!reaches.isEmpty && low.isEmpty && island.minY >= band - pixel,
                      "at \(size) no ship, ring, tag or the island reaches into the band: \(low)", &ok)
                let under = reaches.filter { $0.1.intersects(boxFrame) }.map(\.0)
                check(under.isEmpty && !island.intersects(boxFrame), "at \(size) nothing touches the box: \(under)", &ok)
                // The cards' corner: no ship under the resting cards.
                let corner = scene.clearance.corner
                let cards = page.debugRail.cards.map { scene.convert($0.bounds, from: $0) }
                let hidden = reaches.filter { reach in cards.contains { $0.intersects(reach.1) } }.map(\.0)
                check(cards.allSatisfy { corner.insetBy(dx: -pixel, dy: -pixel).contains($0) } && hidden.isEmpty
                        && !cards.contains { $0.intersects(island) },
                      "at \(size) the resting cards keep their corner, and no ship sits under them: \(hidden)", &ok)
                let room = scene.bounds.insetBy(dx: -pixel, dy: -pixel)
                check(reaches.allSatisfy { room.contains($0.1) } && room.contains(island),
                      "at \(size) every ship and the island are inside the sea", &ok)
                scene.pin(lockFix)
                harness.settle()
                let card = scene.card.frame
                let cardRoom = VegapunkSceneView.cardRoom(size: scene.bounds.size, clearance: scene.clearance)
                check(!scene.card.isHidden && cardRoom.insetBy(dx: -pixel, dy: -pixel).contains(card)
                        && !card.intersects(boxFrame)
                        && scene.card.docked == VegapunkHoverCard.docks(inSea: frame.width),
                      "at \(size) the pinned card \(card) sits over the sea above the band, docked only when narrow",
                      &ok)
                if let ship = node(scene, lockFix), !scene.card.docked {
                    check(ship.debugTagFrame != nil && !card.intersects(ship.debugReachFrame),
                          "at \(size) the card is clear of its ship, its ring and its name: \(card) beside "
                            + "\(ship.debugReachFrame)", &ok)
                }
                scene.pin(nil)
            }
            // A short window shrinks the orbit and keeps the gap, which the
            // checks above measured at every size.
            if orbits.count == sizes.count {
                check(orbits[6] < orbits[5] && orbits[5] < orbits[2] && orbits[4] <= orbits[2],
                      "a shorter window draws a smaller orbit, once the height is what holds it: \(orbits)", &ok)
            }
        }
    }

    // MARK: 2 - pointer and keys

    private static func checkThePointerAndTheKeys(_ ok: inout Bool) {
        print("\n-- the pointer and the keys: pin, keep, let go, hover, a row lights its ship --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, backingScale: 1, opensFirstCall: false)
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
        // Escape while the sea itself holds the keys. A click on the card
        // would put them in a field editor, whose own key bindings send the
        // cancel, and the sea's own handling would go untested.
        window.sendEvent(VegapunkCardViewSelfTest.keyEvent(53, "\u{1B}", in: window))
        check(scene.pinnedID == nil && scene.card.isHidden && window.firstResponder !== scene,
              "Escape, with the sea holding the keys, lets the card go and gives the keys back", &ok)
        _ = ConnectionsCardsSelfTest.realClick(at: ship, in: window)
        check(scene.pinnedID == lockFix && window.firstResponder === scene, "a second click pins it again", &ok)
        window.sendEvent(VegapunkCardViewSelfTest.keyEvent(47, ".", in: window, modifiers: .command))
        check(scene.pinnedID == nil && scene.card.isHidden, "and ⌘. lets it go too", &ok)
        _ = ConnectionsCardsSelfTest.realClick(at: ship, in: window)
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
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, backingScale: 1, opensFirstCall: false)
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
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, backingScale: 1, opensFirstCall: false)
        defer { harness.close() }
        let page = harness.page, scene = page.debugScene
        check(!scene.isActive && still(scene), "a page whose window is not on screen holds still", &ok)
        var reads = harness.snapshots.invocations.count
        onScreen(true, harness)
        answerReads(harness, from: reads)
        check(scene.isActive && moving(scene) && scene.debugGate?.isAttached == true,
              "on screen, it moves and the gate watches", &ok)

        // Low Power Mode keeps the orbit and holds the rest: the captain's
        // Mac sat in it and every ship was parked, which read as broken.
        DecorativeMotionGate.lowPowerOverrideForTests = true
        NotificationCenter.default.post(name: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil)
        VegapunkSnapshotSelfTest.spin { !scene.loopsAllowed }
        let keys = Set(animationKeys(under: scene.stage.superlayer))
        let orbit = Set(VegapunkShipNode.Key.orbit)
        check(!scene.loopsAllowed && scene.orbitAllowed && node(scene, phase0)?.isSailing == true
                && !keys.isEmpty && keys.isSubset(of: orbit),
              "Low Power Mode keeps the ships sailing and holds the wakes, rings and island still: "
                + "\(keys.sorted())", &ok)
        HelmMotion.reducedOverrideForTests = true
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                   object: nil)
        VegapunkSnapshotSelfTest.spin { !scene.orbitAllowed }
        check(still(scene) && !scene.orbitAllowed, "but Reduce Motion with it holds everything still", &ok)
        HelmMotion.reducedOverrideForTests = false
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                   object: nil)
        VegapunkSnapshotSelfTest.spin { scene.orbitAllowed }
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

    // MARK: 5 - the chart's switch

    private static func checkTheChartSwitch(_ ok: inout Bool) {
        print("\n-- the chart: Show chart, kept across pages, and still --")
        let harness = Harness(json: VegapunkSceneSelfTest.mixedJSON(), backingScale: 1, opensFirstCall: false)
        defer { harness.close() }
        let page = harness.page, scene = page.debugScene, chart = page.debugChart, window = harness.window
        let button = page.debugViewButton, motion = page.debugMotionButton
        let reads = harness.snapshots.invocations.count
        onScreen(true, harness)
        answerReads(harness, from: reads)
        let offersPause = { page.drillHeaderActions.contains { $0 === motion } }
        check(page.sceneKind == .orbit && chart.isHidden && !scene.isHidden && sailing(scene) && offersPause()
                && button.title == "Show chart" && button.accessibilityLabel() == "Show chart",
              "the page opens on the orbit, moving, with Show chart and Pause motion", &ok)
        var told = 0
        page.onDrillActionsChanged = { told += 1 }
        button.performClick(nil)
        harness.settle()
        check(AppSettings.shared.vegapunkView == .chart && page.sceneKind == .chart && !chart.isHidden
                && scene.isHidden && chart.window === window && chart.chart?.islands.count == 5 && chart.place != nil,
              "a press draws the chart, an island for each of the five projects, and keeps the choice "
                  + "(\(page.sceneKind), islands \(chart.chart?.islands.count ?? -1), laid out \(chart.place != nil), "
                  + "\(chart.frame))", &ok)
        check(!scene.isActive && still(scene) && chartStill(chart),
              "on screen, the orbit stops while the chart shows, and nothing on the chart moves", &ok)
        check(button.title == "Show orbit" && button.accessibilityLabel() == "Show orbit" && !offersPause()
                && told == 1,
              "the button offers the orbit, and Pause motion leaves the toolbar", &ok)
        let home = harness.home
        let again = VegapunkController(source: VegapunkSnapshotSource(home: { home },
                                                                      runner: VegapunkSnapshotSelfTest.HeldRunner().run,
                                                                      timing: VegapunkSnapshotSelfTest.quick),
                                       drafts: VegapunkDraftStore(directory: harness.draftsFolder))
        _ = again.view
        let laterMotion = again.debugMotionButton
        check(again.sceneKind == .chart && again.debugViewButton.title == "Show orbit"
                && !again.drillHeaderActions.contains { $0 === laterMotion },
              "a page built later still shows the chart, with no Pause motion", &ok)

        guard let ship = chartPoint(of: "flight:c0", in: chart) else {
            fail("the chart never drew flight:c0", &ok)
            return
        }
        _ = ConnectionsCardsSelfTest.realClick(at: ship, in: window)
        check(chart.pinnedID == "flight:c0" && window.firstResponder === chart,
              "fixture: a ship on the chart is pinned and holds the keys", &ok)
        button.performClick(nil)
        harness.settle()
        check(AppSettings.shared.vegapunkView == .orbit && page.sceneKind == .orbit && chart.isHidden
                && !scene.isHidden && scene.isActive && sailing(scene) && offersPause() && told == 2,
              "a second press brings the orbit back, moving, with Pause motion", &ok)
        check(chart.pinnedID == nil && chart.card.isHidden && window.firstResponder !== chart,
              "and the chart lets its pinned card and the keys go", &ok)
        onScreen(false, harness)
    }

    // MARK: 6 - the chart's frames

    private static func checkTheChartsFrames(_ ok: inout Bool) {
        // A page that opens on the chart, as the kept choice makes it.
        AppSettings.shared.vegapunkView = .chart
        for scale: CGFloat in [1, 2] {
            print("\n-- the chart's frames at \(Int(scale))x --")
            let harness = Harness(json: VegapunkSceneSelfTest.mixedJSON(), backingScale: scale, opensFirstCall: false)
            defer { harness.close() }
            let page = harness.page, chart = page.debugChart, window = harness.window
            let pixel = 1 / window.backingScaleFactor
            check(window.backingScaleFactor == scale, "fixture: the window lays out at \(window.backingScaleFactor)x",
                  &ok)
            check(page.sceneKind == .chart && !chart.isHidden && page.debugScene.isHidden && chart.window === window
                    && chart.nodes.count == 12,
                  "a page opened on the chart draws it, with every ship", &ok)
            for size in [NSSize(width: 660, height: 1100), NSSize(width: 1000, height: 1100),
                         NSSize(width: 1280, height: 1100), NSSize(width: 1800, height: 1100),
                         NSSize(width: 1280, height: 620)] {
                window.setContentSize(size)
                harness.settle()
                chart.layoutSubtreeIfNeeded()
                let frame = chart.frame
                let stage = page.debugStage.bounds
                let left = VegapunkController.chartInset(resting: page.debugRail.restingSize)
                let band = page.debugScene.clearance.band
                let inset = VegapunkController.edgeInset
                let expected = CGRect(x: left, y: band, width: stage.width - left - inset,
                                      height: stage.height - band - inset)
                let content = window.contentView?.frame.size ?? .zero
                print("  at \(size): the chart is \(frame.size)")
                check(abs(content.width - size.width) <= pixel && abs(content.height - size.height) <= pixel,
                      "at \(size) the window keeps its size: \(content)", &ok)
                check(abs(frame.minX - expected.minX) <= pixel && abs(frame.maxX - expected.maxX) <= pixel
                        && abs(frame.minY - expected.minY) <= pixel && abs(frame.maxY - expected.maxY) <= pixel,
                      "at \(size) the chart \(frame) fills the page beside the cards and above the band: \(expected)",
                      &ok)
                let boxFrame = chart.superview.map { $0.convert(harness.box.bounds, from: harness.box) } ?? .zero
                let cards = page.debugRail.cards.compactMap { card in chart.superview?.convert(card.bounds, from: card) }
                check(!frame.intersects(boxFrame) && !cards.contains { $0.intersects(frame) },
                      "at \(size) the chart is clear of the box and of the resting cards", &ok)
                guard let place = chart.place else {
                    fail("at \(size) the chart never laid out", &ok)
                    continue
                }
                let paper = place.paper.insetBy(dx: -pixel, dy: -pixel)
                let drawn = chart.nodes.filter { !$0.container.isHidden }
                let off = drawn.filter { !paper.contains($0.drawnFrame) }.map(\.id)
                check(!drawn.isEmpty && off.isEmpty, "at \(size) every ship drawn is on the paper: \(off)", &ok)
                let bare = place.islands.filter { $0.anchors.isEmpty }.map(\.id)
                check(bare.isEmpty, "at \(size) every island shows a ship: \(bare)", &ok)
                guard let first = drawn.first else { continue }
                chart.pin(first.id)
                harness.settle()
                let card = chart.card.frame
                check(!chart.card.isHidden && chart.bounds.insetBy(dx: -pixel, dy: -pixel).contains(card)
                        && chart.card.docked == VegapunkHoverCard.docks(inSea: frame.width),
                      "at \(size) the pinned card \(card) sits inside the chart, docked only when narrow", &ok)
                if !chart.card.docked {
                    check(!card.intersects(first.drawnFrame), "at \(size) the card is clear of its ship", &ok)
                }
                chart.pin(nil)
            }
        }
    }

    // MARK: 7 - the chart's pointer and keys

    private static func checkTheChartsPointer(_ ok: inout Bool) {
        print("\n-- the chart's pointer and keys: a ship, an island, the Log Pose, hover, a row --")
        AppSettings.shared.vegapunkView = .chart
        let harness = Harness(json: VegapunkSceneSelfTest.mixedJSON(), backingScale: 1, opensFirstCall: false)
        defer { harness.close() }
        let page = harness.page, chart = page.debugChart, window = harness.window
        chart.scrollToVisible(chart.bounds)
        harness.settle()
        // AppKit calls this on a window's display pass, which a probe window
        // never runs, so the check makes the same call.
        chart.updateTrackingAreas()
        check(chart.trackingAreas.contains { $0.owner === chart && $0.options.contains(.mouseMoved)
                && $0.options.contains(.mouseEnteredAndExited) && $0.options.contains(.inVisibleRect) },
              "the chart watches the pointer move, enter and leave", &ok)
        guard let place = chart.place, let ship = chartPoint(of: "flight:c0", in: chart),
              let other = chart.nodes.first(where: { $0.id == "flight:c3" }),
              let otherPoint = chartPoint(of: other.id, in: chart) else {
            fail("the chart never drew flight:c0 and flight:c3", &ok)
            return
        }

        // A ship: a click pins its card and takes the keys, Escape lets go.
        let hit = ConnectionsCardsSelfTest.realClick(at: ship, in: window)
        check(hit === chart, "a click on a ship reaches the chart: \(String(describing: hit))", &ok)
        check(chart.pinnedID == "flight:c0" && chart.card.debugTaskID == "c0" && window.firstResponder === chart,
              "a click on a ship pins its card and takes the keys", &ok)
        check(window.firstResponder === chart, "fixture: the chart itself holds the keys", &ok)
        window.sendEvent(VegapunkCardViewSelfTest.keyEvent(53, "\u{1B}", in: window))
        check(chart.pinnedID == nil && chart.card.isHidden && window.firstResponder !== chart,
              "Escape lets it go, and gives the keys back (pinned \(chart.pinnedID ?? "none"), hovered "
                  + "\(chart.hoveredID ?? "none"), card hidden \(chart.card.isHidden), keys with "
                  + "\(String(describing: window.firstResponder)))", &ok)

        // An island: a click keeps its ships bright and dims the others.
        let firstmate = "island:project:firstmate"
        let own = Set(chart.chart?.island(id: firstmate)?.shipIDs ?? [])
        guard let island = place.islands.first(where: { $0.id == firstmate }) else {
            fail("the chart has no firstmate island", &ok)
            return
        }
        let land = chart.convert(island.centre, to: nil)
        check(!own.isEmpty && own.count < chart.nodes.count && chart.shipID(at: island.centre) == nil
                && chart.islandID(at: island.centre) == firstmate,
              "fixture: firstmate's island is open land, with some of the ships", &ok)
        _ = ConnectionsCardsSelfTest.realClick(at: land, in: window)
        let dim = VegapunkChartView.dimmedOpacity
        let wrong = chart.nodes.filter { $0.container.opacity != (own.contains($0.id) ? 1 : dim) }.map(\.id)
        check(chart.focusedIslandID == firstmate && wrong.isEmpty && window.firstResponder === chart,
              "a click on an island dims every other project's ships and takes the keys: \(wrong)", &ok)
        _ = ConnectionsCardsSelfTest.realClick(at: land, in: window)
        check(chart.focusedIslandID == nil && chart.nodes.allSatisfy { $0.container.opacity == 1 },
              "a second click lets it go", &ok)
        guard let paper = openPaper(in: chart) else {
            fail("fixture: the chart has no open paper", &ok)
            return
        }
        let open = chart.convert(paper, to: nil)
        _ = ConnectionsCardsSelfTest.realClick(at: land, in: window)
        _ = ConnectionsCardsSelfTest.realClick(at: open, in: window)
        check(chart.focusedIslandID == nil && window.firstResponder !== chart,
              "a click on open paper lets a picked island go, and the keys", &ok)

        // The Log Pose: a real click opens its call's row.
        let poseRow = chart.chart?.pose.rowID
        check(poseRow == "hold:h1", "fixture: the Log Pose points at the held call: \(poseRow ?? "none")", &ok)
        check(page.debugSelectedID == nil && !page.debugPopover.isOpen && !chart.isCovered,
              "fixture: no card is open over the chart", &ok)
        let pose = chart.debugPoseLabelFrame
        _ = ConnectionsCardsSelfTest.realClick(at: chart.convert(NSPoint(x: pose.midX, y: pose.midY), to: nil),
                                               in: window)
        check(page.debugSelectedID == poseRow && poseRow != nil && page.debugPopover.isOpen && chart.isCovered,
              "a click on the Log Pose opens its call over the chart: \(page.debugSelectedID ?? "none")", &ok)
        window.sendEvent(VegapunkCardViewSelfTest.keyEvent(53, "\u{1B}", in: window))
        check(page.debugSelectedID == nil && !page.debugPopover.isOpen && !chart.isCovered,
              "and Escape closes it, giving the chart its pointer back", &ok)

        // The pointer: the chart's own handlers, which its tracking area
        // calls, with real events.
        check(other.tagMode == .hidden && other.id != chart.litID, "fixture: flight:c3 rests with no tag", &ok)
        if let moved = mouse(.mouseMoved, at: otherPoint, in: window) { chart.mouseMoved(with: moved) }
        check(chart.hoveredID == other.id && chart.card.debugTaskID == "c3" && other.tagMode == .full,
              "the pointer on a ship shows its card and its name", &ok)
        let cardPoint = chart.convert(NSPoint(x: chart.card.frame.midX, y: chart.card.frame.midY), to: nil)
        if let moved = mouse(.mouseMoved, at: cardPoint, in: window) { chart.mouseMoved(with: moved) }
        check(chart.hoveredID == other.id && !chart.card.isHidden, "the pointer on the card keeps it", &ok)
        // Open paper clear of the card, which is out now.
        let clear = openPaper(in: chart).map { chart.convert($0, to: nil) } ?? open
        if let moved = mouse(.mouseMoved, at: clear, in: window) { chart.mouseMoved(with: moved) }
        check(chart.hoveredID == nil && chart.card.isHidden && other.tagMode == .hidden,
              "the pointer on open paper lets it go, and the name with it", &ok)
        if let entered = mouse(.mouseMoved, at: otherPoint, in: window) { chart.mouseEntered(with: entered) }
        if let exited = mouse(.mouseMoved, at: clear, in: window) { chart.mouseExited(with: exited) }
        check(chart.hoveredID == nil && chart.card.isHidden, "the pointer leaving the chart lets it go", &ok)

        // A row picked in the list lights its ship, and a call's row lights
        // the call with its name and "needs you" on one line.
        check(harness.press(row: "flight:c0") && chart.litID == "flight:c0"
                && chart.nodes.filter(\.isLit).map(\.id) == ["flight:c0"],
              "a row picked in the list lights its ship", &ok)
        let call = chart.nodes.first { $0.id == "flight:c1" }
        check(harness.press(row: "question:c1:q1") && chart.litID == "flight:c1" && call?.tagMode == .inline,
              "a call's row lights its ship, its name and needs you on one line", &ok)
    }

    // MARK: 8 - the cards on the sea, and a call over the island

    /// Every label under `view`.
    private static func labels(in view: NSView) -> [NSTextField] {
        view.subviews.flatMap { subview -> [NSTextField] in
            (subview as? NSTextField).map { [$0] } ?? labels(in: subview)
        }
    }

    /// A real click through the window's own event dispatch, which is what
    /// reaches a click recognizer. A direct `mouseDown` never does.
    private static func sendClick(at point: NSPoint, in window: NSWindow) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                 clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { continue }
            window.sendEvent(event)
        }
        // A recognizer may send its action on a later turn of the run loop.
        VegapunkSnapshotSelfTest.spin(for: 0.3)
    }

    private static func checkTheCardsAndTheCall(_ ok: inout Bool) {
        print("\n-- the cards on the sea, and a call over the island --")
        let drafts = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fm-vegapunk-view-drafts-\(UUID().uuidString)", isDirectory: true)
        defer { VegapunkSnapshotSelfTest.remove(drafts) }
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, draftsFolder: drafts, backingScale: 1,
                              opensFirstCall: false)
        defer { harness.close() }
        let page = harness.page, window = harness.window, rail = page.debugRail, scene = page.debugScene
        let popover = page.debugPopover
        let pixel = 1 / window.backingScaleFactor
        let inset = VegapunkController.edgeInset

        // The collapse default: each card one line, a title and a count, and
        // no helper words.
        check(rail.cards.allSatisfy { !$0.isOpen && $0.scroll.isHidden } && page.debugOpenCards.isEmpty
                && page.debugSelectedID == nil && !popover.isOpen,
              "the page opens on the sea: both cards one line, and no card open", &ok)
        for card in rail.cards {
            let words = labels(in: card).filter { !$0.isHiddenOrHasHiddenAncestor }.map(\.stringValue)
            check(words == [card.debugTitle, card.debugCount] && !card.debugCount.isEmpty,
                  "the \(card.debugTitle) card says its title and its count, and nothing else: \(words)", &ok)
        }
        // Whole, and clear of the window's edges, on a wide window and at
        // the page's floor on a short one.
        for size in [NSSize(width: 1280, height: 1100), NSSize(width: 660, height: 520)] {
            window.setContentSize(size)
            harness.settle()
            let content = window.contentView?.bounds ?? .zero
            for card in rail.cards {
                let frame = card.convert(card.bounds, to: nil)
                let whole = [card.titleLabel, card.countLabel].allSatisfy { label in
                    let shown = label.convert(label.bounds, to: card.header)
                    return label.frame.width + 0.5 >= label.fittingSize.width
                        && card.header.bounds.insetBy(dx: -pixel, dy: -pixel).contains(shown)
                }
                check(whole && frame.minX >= inset - pixel && content.maxY - frame.maxY >= inset - pixel
                        && content.contains(frame),
                      "at \(size) the \(card.debugTitle) card shows its whole title and count, \(inset)pt in from "
                        + "the window's edges: \(frame)", &ok)
            }
        }
        window.setContentSize(NSSize(width: 1280, height: 1100))
        harness.settle()

        // A real click on a header opens its card's list, and a second
        // closes it. Ordered in (and still off every display), so the
        // window server delivers the click as it does a real one. The window
        // is not key, as Grand Line is not when the captain clicks it from
        // another app, so this is that first click too: without the header's
        // `acceptsFirstMouse` the click only brings the window forward, and
        // this check fails (measured).
        window.orderFront(nil)
        harness.settle()
        let decisions = rail.decisions
        check(!window.isKeyWindow, "fixture: the window is not key, so the click below is a first click", &ok)
        sendClick(at: ConnectionsCardsSelfTest.centre(of: decisions.header), in: window)
        harness.settle()
        check(decisions.isOpen && !decisions.scroll.isHidden && page.debugOpenCards == [.decisions]
                && !rail.tasks.isOpen && decisions.header.accessibilityValue() as? String == "expanded",
              "a click on Decisions opens its list, and only its own", &ok)
        sendClick(at: ConnectionsCardsSelfTest.centre(of: decisions.header), in: window)
        harness.settle()
        check(!decisions.isOpen && decisions.scroll.isHidden && page.debugOpenCards.isEmpty,
              "a second click closes it", &ok)

        // A call opens over the island, the page dimmed behind it.
        let call = "hold:grandline-palette-call"
        check(harness.press(row: call) && popover.isOpen && scene.isCovered && harness.card.shown?.taskID != nil,
              "a call pressed on Decisions opens its card", &ok)
        let column = popover.debugColumn.convert(popover.debugColumn.bounds, to: nil)
        let scrim = popover.debugScrim.convert(popover.debugScrim.bounds, to: nil)
        let stage = page.debugStage.convert(page.debugStage.bounds, to: nil)
        let island = scene.convert(scene.island.drawnFrame, to: nil)
        check(abs(column.midX - island.midX) <= pixel + 0.5 && column.contains(NSPoint(x: island.midX, y: island.midY)),
              "the card is centred over the island: \(column) over \(island)", &ok)
        // This Mac's own scroll bar setting decides nothing here: a legacy
        // scroller would take its track out of the card's width, and CI's
        // runner shows scroll bars always.
        check(popover.scroll.scrollerStyle == .overlay,
              "the card's column scrolls with an overlay scroller, so no track narrows the card", &ok)
        check(abs(scrim.minX - stage.minX) <= pixel && abs(scrim.maxX - stage.maxX) <= pixel
                && abs(scrim.minY - stage.minY) <= pixel && abs(scrim.maxY - stage.maxY) <= pixel,
              "the dimmed sea covers the whole page: \(scrim)", &ok)
        let root = window.contentView?.superview
        let under = [decisions.header, harness.box].map { view in
            root?.hitTest(ConnectionsCardsSelfTest.centre(of: view))?.isDescendant(of: popover) == true
        }
        check(under == [true, true], "the cards and the box are under it, and take no click: \(under)", &ok)
        window.sendEvent(VegapunkCardViewSelfTest.keyEvent(53, "\u{1B}", in: window))
        harness.settle()
        check(!popover.isOpen && page.debugSelectedID == nil && !scene.isCovered
                && window.firstResponder === page.debugStage,
              "Escape closes it, and the page keeps the keys", &ok)

        // A typed answer outlives a close by accident.
        check(harness.press(row: call), "fixture: the call opens again", &ok)
        let words = "Keep the blue hour, and the lighthouse."
        harness.type(words)
        let dimmed = NSPoint(x: stage.minX + 6, y: stage.midY)
        check(!column.contains(dimmed), "fixture: the point is on the dimmed sea, clear of the card", &ok)
        let hit = ConnectionsCardsSelfTest.realClick(at: dimmed, in: window)
        harness.settle()
        check(hit === popover.debugScrim && !popover.isOpen && page.debugSelectedID == nil,
              "a click on the dimmed sea closes it: \(String(describing: hit.map { type(of: $0) }))", &ok)
        check(harness.press(row: call) && harness.card.replyField.string == words,
              "and the words typed are there when the call opens again: \(harness.card.replyField.string)", &ok)
        window.sendEvent(VegapunkCardViewSelfTest.keyEvent(53, "\u{1B}", in: window))
        harness.settle()

        // A ship opens its own small card, never the call. A ship that needs
        // you offers its call, which opens over the island.
        guard let working = point(of: phase0, in: scene), let waiting = point(of: lockFix, in: scene) else {
            fail("the fixture's ships are not drawn", &ok)
            return
        }
        _ = ConnectionsCardsSelfTest.realClick(at: working, in: window)
        check(scene.pinnedID == phase0 && !scene.card.isHidden && !popover.isOpen
                && scene.card.debugTaskID == "grandline-vegapunk-phase0" && !scene.card.debugOpenCallShown,
              "a click on a working ship opens its own small card, with no call to open", &ok)
        _ = ConnectionsCardsSelfTest.realClick(at: waiting, in: window)
        let lockCall = scene.calls[lockFix]
        check(scene.pinnedID == lockFix && !popover.isOpen && scene.card.debugOpenCallShown && lockCall != nil,
              "a ship that needs you offers its call: \(lockCall ?? "none")", &ok)
        scene.card.openCallButton.performClick(nil)
        harness.settle()
        check(popover.isOpen && page.debugSelectedID == lockCall && harness.card.shown?.taskID == "grandline-lock-fix"
                && scene.pinnedID == nil && scene.card.isHidden,
              "Open the call opens it over the island, and lets the ship's card go", &ok)
    }
}

// MARK: - The card enhancements (C1 to C21), in a window

extension VegapunkCardViewSelfTest {

    static let lockFix = "grandline-lock-fix"
    static let lockQuestionRow = "question:grandline-lock-fix:lock-copy"
    static let lockQuestion = "Should the lock screen say Locked or Grand Line is locked?"

    /// What the crew sender was given, recorded off the main thread.
    final class SentToCrew: @unchecked Sendable {
        private let lock = NSLock()
        private var sends: [(taskID: String, text: String, key: String?)] = []
        private var next: FleetReplyOutcome = .confirmed

        var outcome: FleetReplyOutcome {
            get { lock.withLock { next } }
            set { lock.withLock { next = newValue } }
        }

        var all: [(taskID: String, text: String, key: String?)] { lock.withLock { sends } }

        func record(_ taskID: String, _ text: String, _ key: String?) -> FleetReplyOutcome {
            lock.withLock {
                sends.append((taskID, text, key))
                return next
            }
        }
    }

    /// The fixture with the lock-fix question's words replaced, or nil when
    /// the fixture drifted.
    static func json(lockQuestion words: String) -> String? {
        let json = VegapunkSnapshotSelfTest.fullJSON
        guard json.contains(lockQuestion) else { return nil }
        return json.replacingOccurrences(of: lockQuestion, with: words)
    }

    // MARK: C11, C12, C16, C17

    private static func checkAnsweringACrewQuestion(_ ok: inout Bool) {
        print("\n-- a crew question, answered on its card (C11, C12, C16, C17) --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card
        let sent = SentToCrew()
        harness.actions.crewSender = { taskID, text, key in sent.record(taskID, text, key) }
        guard harness.press(row: lockQuestionRow) else {
            fail("the crew question's row could not be picked", &ok)
            return
        }
        check(card.debugButtonTitles == [VegapunkDeskModel.openInCrewTitle, VegapunkDeskModel.sendToCrewTitle]
                && card.debugKeys == ["", ""] && card.commandBox.debugLines.map(\.key) == ["\u{2318}1", "\u{2318}2"]
                && card.debugReplyShown
                && card.debugReplyCaption == "Your answer to the crewmate, in words",
              "C12: Send to crewmate is the default, with a reply field, and Open in Crew beside it: "
                + "\(card.debugButtonTitles)", &ok)
        check(lines(card) == ["\u{2318}1 fm-send.sh \(lockFix) --resolve-key lock-copy <your answer>"],
              "C12: the box shows the one command Send runs, with this question's key: \(lines(card))", &ok)
        check(card.debugButtonTooltips == [VegapunkDeskModel.openInCrewHelp + " (\u{2318}2)",
                                           VegapunkDeskModel.sendToCrewHelp + " (\u{2318}1)"]
                && card.debugClosing.isEmpty
                && card.commandBox.debugWellText.contains("Send to crewmate types your answer into the crewmate"
                    + "\u{2019}s session, the way Crew sends it."),
              "C17 and FA-UI-06: the closing no longer repeats the key list, and each button says what it does in its tooltip: "
                + "\(card.debugButtonTooltips)", &ok)
        check(card.commandBox.debugCaption == VegapunkActions.words(for: .needsWords),
              "C17: with no words the box says what is missing, and leaves where they go to the closing: "
                + "\(card.commandBox.debugCaption)", &ok)

        // C11: Open in Crew names this question.
        check(harness.command(2) && harness.crewOpened == 1 && harness.crewOpenedWith?.taskID == lockFix
                && harness.crewOpenedWith?.key == "lock-copy",
              "C11: \u{2318}2 opens Crew on this very question: \(String(describing: harness.crewOpenedWith))", &ok)

        // Nothing to send, then a locked app: nothing reaches the sender.
        _ = harness.command(1)
        harness.turn()
        check(sent.all.isEmpty && !card.debugStatus.isEmpty && card.sending == nil,
              "C12: Send with no words sends nothing, and says why: \(card.debugStatus)", &ok)
        harness.type("Say Locked.")
        check(card.commandBox.debugCaption == "\(VegapunkActions.answerPlaceholder) is these words:"
                && card.commandBox.debugPreview == "Say Locked.",
              "C17: with words the box shows them, and does not say the closing again: "
                + "\(card.commandBox.debugCaption)", &ok)
        AppLockGate.shared.setLocked(true)
        _ = harness.command(1)
        harness.turn()
        check(sent.all.isEmpty && card.debugStatus == VegapunkActions.Refusal.locked.message,
              "C12: a locked app sends nothing, under its own lock case (GL-09): \(card.debugStatus)", &ok)
        AppLockGate.shared.setLocked(false)

        // A failed send: one sentence, the words kept, the reason in a fold.
        let reason = "fm-send.sh: refusing \(lockFix): no open decision lock-copy\ngh: exit status 1"
        sent.outcome = .failed(reason)
        _ = harness.command(1)
        VegapunkSnapshotSelfTest.spin { sent.all.count == 1 && card.sending == nil }
        harness.settle()
        let first = sent.all.first
        check(first?.taskID == lockFix && first?.text == "Say Locked." && first?.key == "lock-copy",
              "C12: Send hands Crew's sender the words and this question's own key: \(String(describing: first))",
              &ok)
        check(!card.settled && card.debugStatus == "Reply not sent: no open decision lock-copy."
                && card.replyField.string == "Say Locked." && card.debugButtonsEnabled.last == true,
              "C12 and C16: a failed send says one sentence, and keeps the words for another try: "
                + "\(card.debugStatus)", &ok)
        card.debugOutputFold?.debugToggle()
        harness.settle()
        check(card.debugOutputFold?.debugTitle == "What fm-send.sh said"
                && card.debugOutputFold?.debugBlock?.debugText == reason
                && card.debugOutputFold?.debugBlock?.debugClipped == false,
              "C16: and what fm-send.sh said, whole, in its fold, its last line not cut", &ok)

        // A confirmed send settles the card and reads the fleet again.
        let reads = harness.snapshots.invocations.count
        sent.outcome = .confirmed
        _ = harness.command(1)
        VegapunkSnapshotSelfTest.spin { card.settled }
        harness.settle()
        check(sent.all.count == 2 && card.settled && card.debugStatus == FleetReplyOutcome.confirmed.message
                && card.debugButtonsEnabled.last == false && card.debugOutputFold == nil,
              "C12: a confirmed send settles the card, in Crew's words: \(card.debugStatus)", &ok)
        VegapunkSnapshotSelfTest.spin { harness.snapshots.invocations.count > reads }
        check(harness.snapshots.invocations.count > reads, "C12: and the fleet is read again", &ok)
        _ = harness.command(1)
        harness.turn()
        check(sent.all.count == 2, "C12: a settled card sends nothing more", &ok)
    }

    private static func checkACrewSendNobodyConfirmed(_ ok: inout Bool) {
        print("\n-- a crew send the crewmate did not confirm (C12, C16) --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card
        let sent = SentToCrew()
        let log = "typed into fm-grandline-lock-fix\nno acknowledgement within 8s"
        sent.outcome = .sentUnconfirmed(log)
        harness.actions.crewSender = { taskID, text, key in sent.record(taskID, text, key) }
        guard harness.press(row: lockQuestionRow) else {
            fail("the crew question's row could not be picked", &ok)
            return
        }
        harness.type("Say Locked.")
        _ = harness.command(1)
        VegapunkSnapshotSelfTest.spin { card.settled }
        harness.settle()
        card.debugOutputFold?.debugToggle()
        check(sent.all.count == 1 && card.settled
                && card.debugStatus == FleetReplyOutcome.sentUnconfirmed(log).message
                && card.debugOutputFold?.debugTitle == "What fm-send.sh said"
                && card.debugOutputFold?.debugBlock?.debugText == log,
              "C12: typed but not confirmed settles the card, so nothing invites a resend, and the fold keeps "
                + "what fm-send.sh said: \(card.debugStatus)", &ok)
    }

    // MARK: FA-B-03, FA-B-04 and FA-B-06 (the full-app review of 2026-12-23)

    /// FA-B-03: an answer to a crewmate is sent once, however the captain
    /// walks the cards while it is on its way. The card view forgets a send
    /// when J shows another card, and K used to bring the question back with
    /// ⌘1 live and the words refilled from the draft, so a second
    /// `fm-send.sh` typed the same answer into the session again. The sender
    /// here holds the first send until the case lets it go, so the state
    /// between the two presses can be read.
    private static func checkACrewAnswerIsSentOnce(_ ok: inout Bool) {
        print("\n-- a crew answer is sent once, even when its card is left and opened again mid-send (FA-B-03) --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card, window = harness.window, page = harness.page
        let sent = SentToCrew()
        let held = DispatchSemaphore(value: 0)
        harness.actions.crewSender = { taskID, text, key in
            let outcome = sent.record(taskID, text, key)
            held.wait()
            return outcome
        }
        // Lets go of any send still held, however the case ends.
        defer { for _ in 0..<4 { held.signal() } }
        guard harness.press(row: lockQuestionRow) else {
            fail("the crew question's row could not be picked", &ok)
            return
        }
        let words = "Say Locked."
        harness.type(words)
        _ = harness.command(1)
        VegapunkSnapshotSelfTest.spin { sent.all.count == 1 }
        check(sent.all.count == 1 && card.sending == .replyCrew && harness.actions.isReplyingToCrew(lockFix),
              "fixture: the first \u{2318}1 started a send that is still on its way", &ok)

        window.makeFirstResponder(card)
        harness.key(38, "j")
        check(page.debugSelectedID != lockQuestionRow,
              "fixture: J opened another card: \(page.debugSelectedID ?? "none")", &ok)
        window.makeFirstResponder(card)
        harness.key(40, "k")
        check(page.debugSelectedID == lockQuestionRow && card.replyField.string == words,
              "fixture: K brought the question back with its words: \(card.replyField.string)", &ok)
        check(card.sending == .replyCrew && card.debugStatus == VegapunkController.crewReplyingStatus.text
                && card.debugButtonsEnabled.last == false,
              "FA-B-03: back on the card mid-send, it still says the answer is on its way, with Send off: "
                + "\(String(describing: card.sending)), \(card.debugStatus), \(card.debugButtonsEnabled)", &ok)

        _ = harness.command(1)
        VegapunkSnapshotSelfTest.spin(for: 0.3)
        check(sent.all.count == 1,
              "FA-B-03: \u{2318}1 again while the answer is on its way sends nothing more: \(sent.all.count) sends",
              &ok)

        held.signal()
        VegapunkSnapshotSelfTest.spin { card.settled }
        harness.settle()
        check(sent.all.count == 1 && card.settled && card.debugStatus == FleetReplyOutcome.confirmed.message
                && !harness.actions.isReplyingToCrew(lockFix),
              "FA-B-03: the one send lands and settles the card, and the crewmate is free for the next answer: "
                + "\(sent.all.count) sends, \(card.debugStatus)", &ok)
    }

    /// FA-B-04: a question reworded under typed words keeps the words.
    ///
    /// A refresh that brings the same card asking in other words (firstmate
    /// edited the held call, or the crewmate asked again under the same key)
    /// used to empty the field, and the next flush then deleted the draft on
    /// disk too. Two ways in: the card open while the words change, and the
    /// card away, its words in a draft, while they change.
    private static func checkARewordedQuestionKeepsTheWords(_ ok: inout Bool) {
        print("\n-- a reworded question keeps the words typed for it (FA-B-04) --")
        let reworded = "Should the lock screen say Locked, Grand Line is locked, or nothing at all?"
        guard let rewordedJSON = json(lockQuestion: reworded) else {
            fail("fixture: the lock question's words are not in the snapshot fixture", &ok)
            return
        }
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card, window = harness.window, page = harness.page
        let key = "question:\(lockFix):lock-copy"
        let notice = "The question changed. Your words were kept."
        func land(_ json: String) {
            let index = harness.snapshots.invocations.count
            page.debugRefreshButton.performClick(nil)
            VegapunkSnapshotSelfTest.spin { harness.snapshots.invocations.count > index }
            harness.snapshots.complete(index, with: VegapunkSnapshotSelfTest.exited(json))
            VegapunkSnapshotSelfTest.spin { !harness.source.isReading }
            harness.settle()
        }
        func kept() -> VegapunkDraft? { VegapunkDraftStore(directory: harness.draftsFolder).storedDraft(for: key) }
        guard harness.press(row: lockQuestionRow) else {
            fail("the crew question's row could not be picked", &ok)
            return
        }
        let firstWording = card.shown?.questionDigest
        let words = "Say Locked, and keep it short."
        harness.type(words)

        // 1. The card is open when its question is reworded.
        land(rewordedJSON)
        let secondWording = card.shown?.questionDigest
        check(page.debugSelectedID == lockQuestionRow && card.shown?.id == lockQuestionRow
                && secondWording != firstWording,
              "fixture: the refresh reworded the open card's question, under the same card", &ok)
        check(card.replyField.string == words && card.debugStatus == notice,
              "FA-B-04: the reworded question keeps the words typed for it, and says so: "
                + "\(card.replyField.string), \(card.debugStatus)", &ok)
        window.makeFirstResponder(card)
        harness.key(38, "j")
        check(page.debugSelectedID != lockQuestionRow, "fixture: J opened another card", &ok)
        check(kept()?.reply == words && kept()?.question == secondWording,
              "FA-B-04: leaving the card keeps its words on disk, under the question they answer now: "
                + "\(String(describing: kept()))", &ok)

        // 2. The card is away, its words in a draft, when the question is
        //    reworded again.
        land(VegapunkSnapshotSelfTest.fullJSON)
        window.makeFirstResponder(card)
        harness.key(40, "k")
        check(page.debugSelectedID == lockQuestionRow && card.shown?.questionDigest == firstWording,
              "fixture: K opened the card again, asking in its first words", &ok)
        check(card.replyField.string == words && card.debugStatus == notice,
              "FA-B-04: a draft kept for an earlier wording still brings its words back, and says so: "
                + "\(card.replyField.string), \(card.debugStatus)", &ok)
        window.makeFirstResponder(card)
        harness.key(38, "j")
        check(kept()?.reply == words && kept()?.question == firstWording,
              "FA-B-04: and leaving it again does not delete that draft: \(String(describing: kept()))", &ok)
    }

    /// FA-B-06: a follow-up typed in a thread while its note is on the way
    /// survives the captain moving to another card before the note lands.
    /// The note landing off the thread used to remove the thread's draft
    /// whatever it held. The words that were sent still go.
    private static func checkAFollowUpTypedDuringASendIsKept(_ ok: inout Bool) {
        print("\n-- a thread follow-up typed during a send survives a move to another card (FA-B-06) --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let card = harness.card, window = harness.window, page = harness.page, thread = harness.thread
        guard let task = card.shown?.taskID, let first = page.debugSelectedID else {
            fail("fixture: no call is open", &ok)
            return
        }
        let key = VegapunkController.threadDraftKey(task)
        func kept() -> VegapunkDraft? { VegapunkDraftStore(directory: harness.draftsFolder).storedDraft(for: key) }
        func typeInThread(_ words: String) {
            window.makeFirstResponder(thread.replyField.textView)
            thread.replyField.textView.selectAll(nil)
            thread.replyField.textView.insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        /// Sends `words` from the thread, then J to the next card while the
        /// note is still on its way, typing `followUp` first when there is one.
        func sendThenLeave(_ words: String, followUp: String?) -> Int? {
            window.makeFirstResponder(card)
            harness.key(36, "\r")
            typeInThread(words)
            harness.key(36, "\r")
            let index = harness.writes.invocations.count - 1
            guard thread.isSending, harness.notes.last?.body.hasSuffix(words) == true else { return nil }
            if let followUp { typeInThread(followUp) }
            window.makeFirstResponder(card)
            harness.key(38, "j")
            return page.debugSelectedID != first ? index : nil
        }

        let followUp = "And is C open too?"
        guard let index = sendThenLeave("Is B still open?", followUp: followUp) else {
            fail("fixture: the thread's note did not start, or J did not leave the card", &ok)
            return
        }
        check(kept()?.reply == followUp, "fixture: moving on kept the follow-up as the thread's draft", &ok)
        noteRan(harness, index, requestID: harness.notes.last?.requestID ?? "")
        VegapunkSnapshotSelfTest.spin { !thread.isSending }
        check(kept()?.reply == followUp,
              "FA-B-06: the note landing while the captain is on another card leaves the follow-up typed after it: "
                + "\(String(describing: kept()))", &ok)
        window.makeFirstResponder(card)
        harness.key(40, "k")
        check(page.debugSelectedID == first && thread.words == followUp,
              "FA-B-06: and the thread shows it again on the way back: \(thread.words)", &ok)

        // The other half: words that are only what was sent still go, so
        // nothing invites sending them twice.
        let only = "Is D still open?"
        guard let second = sendThenLeave(only, followUp: nil) else {
            fail("fixture: the second note did not start, or J did not leave the card", &ok)
            return
        }
        check(kept()?.reply == only, "fixture: moving on kept the sent words as the thread's draft", &ok)
        noteRan(harness, second, requestID: harness.notes.last?.requestID ?? "")
        VegapunkSnapshotSelfTest.spin { kept() == nil }
        check(kept() == nil, "FA-B-06: a draft holding only the sent words is removed when they land", &ok)
    }

    // MARK: C15

    private static func checkWalkingTheWaitingCards(_ ok: inout Bool) {
        print("\n-- J and K walk the waiting cards (C15) --")
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let window = harness.window, card = harness.card, page = harness.page
        let ids = page.debugDesk.sections.first { $0.id == .waiting }?.rows.filter { $0.card != nil }.map(\.id) ?? []
        check(ids.count >= 2 && page.debugSelectedID == ids.first && card.debugPosition == "1 of \(ids.count)",
              "C15: the first waiting card says where it is: \(card.debugPosition) of \(ids)", &ok)
        guard ids.count >= 2 else { return }
        check([card.headlineText, card.bodyText, card.reviewText].allSatisfy { $0.chips.isEmpty },
              "fixture: the first waiting card's words carry no chip", &ok)
        check(!card.debugKeysShown, "C13: a card with no chips shows no chip keys", &ok)
        harness.type("Words for the first call.")
        window.makeFirstResponder(card)
        harness.key(38, "j")
        check(page.debugSelectedID == ids[1] && card.debugPosition == "2 of \(ids.count)",
              "C15: J opens the next waiting card: \(page.debugSelectedID ?? "none"), \(card.debugPosition)", &ok)
        window.makeFirstResponder(card)
        harness.key(40, "k")
        check(page.debugSelectedID == ids[0] && card.replyField.string == "Words for the first call.",
              "C15: K the previous, with the words typed on it still there: \(card.replyField.string)", &ok)
        window.makeFirstResponder(card)
        harness.key(40, "k")
        check(page.debugSelectedID == ids.last, "C15: K from the first wraps round to the last", &ok)
        card.debugPressNext()
        harness.settle()
        check(page.debugSelectedID == ids[0], "C15: the header's chevron does what J does", &ok)
        card.debugPressPrevious()
        harness.settle()
        check(page.debugSelectedID == ids.last, "C15: and its up chevron does what K does", &ok)
        card.debugPressNext()
        harness.settle()
        // A letter typed in the reply field is a letter, not a step.
        harness.type("j")
        check(page.debugSelectedID == ids[0] && card.replyField.string.hasSuffix("j"),
              "C15: J in the reply field types a j", &ok)
    }

    // MARK: C1, C2, C5, C13

    /// A crew question whose words carry three links and a path.
    static let chipsQuestion = reviewQuestion + " The notes are in data/grandline-lock-fix/report.md."

    private static func checkChipsOnTheCard(_ ok: inout Bool) {
        print("\n-- links and paths as chips in the card's words (C1, C2, C5, C13) --")
        guard let json = json(lockQuestion: chipsQuestion) else {
            fail("fixture: the lock-fix question drifted", &ok)
            return
        }
        let report = "/tmp/fm-fixture-home/data/grandline-lock-fix/report.md"
        VegapunkPathCheck.shared.forgetForTests()
        VegapunkPathCheck.existsOverrideForTests = { $0 == report }
        var opened: [URL] = []
        var revealed: [URL] = []
        WebNavigationPolicy.openerForTests = { opened.append($0) }
        MainActor.assumeIsolated { VegapunkChipActions.revealerForTests = { revealed.append($0) } }
        let board = NSPasteboard(name: NSPasteboard.Name("fm.selftest.vegapunk-chips.\(getpid())"))
        board.clearContents()
        HelmCommandBlock.pasteboardOverrideForTests = board
        defer {
            VegapunkPathCheck.existsOverrideForTests = nil
            VegapunkPathCheck.shared.forgetForTests()
            WebNavigationPolicy.openerForTests = nil
            MainActor.assumeIsolated { VegapunkChipActions.revealerForTests = nil }
            HelmCommandBlock.pasteboardOverrideForTests = nil
            board.releaseGlobally()
        }
        let harness = Harness(json: json)
        defer { harness.close() }
        let window = harness.window, card = harness.card
        window.autorecalculatesKeyViewLoop = true
        guard harness.press(row: lockQuestionRow) else {
            fail("the crew question's row could not be picked", &ok)
            return
        }
        harness.settle()
        check(card.debugHeadline == "Lock copy is ready", "C5: the headline is the first sentence: \(card.debugHeadline)",
              &ok)
        check(card.debugTaskWords == "Task \u{00B7} Lock screen fix",
              "C5: the task's own words sit under the body: \(card.debugTaskWords)", &ok)
        let chips = card.bodyText.chips
        check(chips.map(\.model.kind) == [.link, .link, .link, .path],
              "C1 and C2: three links and a path, as chips in the body's words: \(chips.map(\.model.kind))", &ok)
        let textViews = card.bodyText.debugTextViews
        check(!chips.isEmpty && chips.allSatisfy { chip in
                textViews.contains { chip.isDescendant(of: $0) } && chip.frame.width > 20 && !chip.isHidden },
              "C1: each chip is a real control hosted inline in the words' text view (TextKit 2)", &ok)
        check(chips.dropFirst().first?.model.name == "Artifact" && chips.dropFirst(2).first?.model.name == "Lavish board"
                && chips.dropFirst(2).first?.debugTag == "This Mac",
              "C1: a chip is named by its link's shape, and a loopback board says it is on this Mac", &ok)
        // Drawn whole: the renders showed "Artif\u{2026}" and "loc\u{2026}copy" with room to spare, from
        // labels 2pt short of what their cells draw in.
        let everyChip = [card.headlineText, card.bodyText, card.reviewText].flatMap(\.chips)
        let cut = everyChip.flatMap(\.debugCutShort)
        check(everyChip.count == 5 && cut.isEmpty,
              "C1 and C2: every chip draws its words whole, unless its line made it shorten them: cut \(cut) of "
                + "\(everyChip.count) chips", &ok)
        let keys = card.debugKeyGaps
        check(keys.slack > 40, "fixture: the keys row is wider than its keys, so they have room to drift: "
                + "\(keys.slack)pt", &ok)
        check(card.debugKeysShown && abs(keys.lead) < 0.5 && keys.gaps.count == 4
                && keys.gaps.allSatisfy { $0 >= 0 && $0 <= HelmMetrics.s2 },
              "C13: a card with chips shows its keys, at the row's start, each beside its words: \(keys)", &ok)

        // Copy and Open, by click.
        chips.first?.copyButton.performClick(nil)
        check(board.string(forType: .string) == "https://example.com/notes"
                && chips.first?.debugCopySymbol == "checkmark",
              "C1: Copy puts the exact link on the pasteboard, and its icon says it did: "
                + "\(board.string(forType: .string) ?? "nil"), \(chips.first?.debugCopySymbol ?? "nil")", &ok)
        chips.dropFirst(2).first?.mainButton?.performClick(nil)
        check(opened.last?.absoluteString == "http://127.0.0.1:4387/session/40124d7389a935ca",
              "C1: Open hands the board to the browser: \(opened)", &ok)
        let path = chips.last
        check(path?.reveal == .found && path?.debugShowsMain == true,
              "C2: a path found on this Mac offers Show in Finder", &ok)
        path?.mainButton?.performClick(nil)
        check(revealed.map(\.path) == [report] && opened.count == 1,
              "C2: Show in Finder selects the file, and nothing opens: \(revealed)", &ok)

        // C13: the keys.
        window.makeFirstResponder(card)
        var tabs = 0
        while !(window.firstResponder is VegapunkChip), tabs < 8 {
            harness.key(48, "\t")
            tabs += 1
        }
        let focused = window.firstResponder as? VegapunkChip
        check(focused?.model.value == "https://example.com/notes",
              "C13: Tab from the card reaches its first chip, in reading order: "
                + "\(focused?.model.value ?? String(describing: window.firstResponder)) after \(tabs) Tab(s)", &ok)
        harness.key(48, "\t")
        check((window.firstResponder as? VegapunkChip)?.model.name == "Artifact",
              "C13: and Tab again reaches the next chip", &ok)
        harness.key(48, "\t", .shift)
        check((window.firstResponder as? VegapunkChip)?.model.value == "https://example.com/notes",
              "C13: Shift-Tab goes back a chip", &ok)
        harness.key(48, "\t")
        harness.key(36, "\r")
        check(opened.last?.absoluteString == "https://claude.ai/code/artifact/d494b9bd",
              "C13: Return on a chip runs its main action: \(opened)", &ok)
        board.clearContents()
        // Edit > Copy, as the menu sends it along the focused chain.
        _ = window.firstResponder?.tryToPerform(#selector(NSText.copy(_:)), with: nil)
        check(board.string(forType: .string) == "https://claude.ai/code/artifact/d494b9bd",
              "C13: Copy on a focused chip copies its value", &ok)
        harness.key(53, "\u{1B}")
        check(window.firstResponder === card, "C13: Escape on a chip gives the keyboard back to the card", &ok)
        let before = opened.count
        harness.key(31, "o")
        check(opened.count == before + 1
                && opened.last?.absoluteString == "http://127.0.0.1:4387/session/40124d7389a935ca"
                && card.debugMainLinkKeyShown,
              "C13: O on the card opens its main link, the review page: \(opened)", &ok)
    }

    // MARK: C14

    private static func checkTheHeaderMenu(_ ok: inout Bool) {
        print("\n-- the header's menu (C14) --")
        guard let json = json(lockQuestion: chipsQuestion) else {
            fail("fixture: the lock-fix question drifted", &ok)
            return
        }
        let board = NSPasteboard(name: NSPasteboard.Name("fm.selftest.vegapunk-menu.\(getpid())"))
        board.clearContents()
        HelmCommandBlock.pasteboardOverrideForTests = board
        var looked: [URL] = []
        var revealed: [URL] = []
        MainActor.assumeIsolated { VegapunkQuickLook.presenterForTests = { looked.append($0) } }
        MainActor.assumeIsolated { VegapunkChipActions.revealerForTests = { revealed.append($0) } }
        defer {
            HelmCommandBlock.pasteboardOverrideForTests = nil
            MainActor.assumeIsolated { VegapunkQuickLook.presenterForTests = nil }
            MainActor.assumeIsolated { VegapunkChipActions.revealerForTests = nil }
            board.releaseGlobally()
        }
        let harness = Harness(json: json)
        defer { harness.close() }
        let card = harness.card
        guard harness.press(row: lockQuestionRow), let shown = card.shown else {
            fail("the crew question's row could not be picked", &ok)
            return
        }
        let folder = "/tmp/fm-fixture-home/data/\(lockFix)"
        let brief = folder + "/brief.md"
        check(shown.files.folder == folder && shown.files.brief == brief && shown.files.report == folder + "/report.md",
              "fixture: the card knows its folder, its brief and the report its task names: "
                + "\(String(describing: shown.files))", &ok)
        let menu = card.debugHeaderMenu(exists: { $0 == folder || $0 == brief })
        let titles = menu.items.map { $0.isSeparatorItem ? "-" : $0.title }
        check(titles == ["Copy the card as text", "Copy the task id", "Copy the main link", "-",
                         "Show the task folder in Finder", "Quick Look the brief"],
              "C14: the menu copies, then opens, with a report not found on this Mac left out: \(titles)", &ok)
        let missing = card.debugHeaderMenu(exists: { _ in false }).items.map(\.title)
        check(!missing.contains("Quick Look the brief") && !missing.contains("Show the task folder in Finder"),
              "C14: a brief or folder not found is not offered: \(missing)", &ok)
        func choose(_ title: String) {
            guard let index = menu.items.firstIndex(where: { $0.title == title }) else { return }
            menu.performActionForItem(at: index)
            harness.settle()
        }
        choose("Copy the card as text")
        check(board.string(forType: .string) == shown.asText && shown.asText.contains("Task: \(lockFix)")
                && shown.asText.contains("Key: lock-copy"),
              "C14: Copy the card as text copies its words and its facts", &ok)
        choose("Copy the task id")
        check(board.string(forType: .string) == lockFix, "C14: Copy the task id", &ok)
        choose("Copy the main link")
        check(board.string(forType: .string) == "http://127.0.0.1:4387/session/40124d7389a935ca",
              "C14: Copy the main link copies the review page", &ok)
        choose("Show the task folder in Finder")
        check(revealed.map(\.path) == [folder], "C14: the folder is shown in Finder, and nothing opens", &ok)
        choose("Quick Look the brief")
        check(looked.map(\.path) == [brief], "C14: Quick Look shows the brief: \(looked)", &ok)
        AppLockGate.shared.setLocked(true)
        choose("Quick Look the brief")
        check(looked.count == 1, "C14: a locked app shows nothing in Quick Look (GL-09)", &ok)
        AppLockGate.shared.setLocked(false)
    }

    // MARK: C9

    private static func checkALongBodyFolds(_ ok: inout Bool) {
        print("\n-- a long body folds, with Show all (C9) --")
        let sentence = "The lock screen copy reads differently on a small window and a large one. "
        guard let json = json(lockQuestion: "Lock copy needs a call. " + String(repeating: sentence, count: 14)) else {
            fail("fixture: the lock-fix question drifted", &ok)
            return
        }
        let harness = Harness(json: json)
        defer { harness.close() }
        let body = harness.card.bodyText
        guard harness.press(row: lockQuestionRow) else {
            fail("the crew question's row could not be picked", &ok)
            return
        }
        harness.settle()
        let full = body.debugTextViews.first?.contentHeight() ?? 0
        let lines = body.debugTextViews.first?.lineBounds().count ?? 0
        check(lines > VegapunkCardView.bodyFoldLines + VegapunkRichText.minimumHidden,
              "fixture: the body runs past the fold: \(lines) lines", &ok)
        check(body.debugFolds && body.debugFoldTitle.hasPrefix("Show all") && body.debugVisibleHeight < full - 20,
              "C9: the body folds after \(VegapunkCardView.bodyFoldLines) lines, with Show all: "
                + "\(body.debugFoldTitle), \(body.debugVisibleHeight)pt of \(full)pt", &ok)
        body.debugPressFold()
        harness.settle()
        check(body.debugFoldTitle == "Show less" && body.debugVisibleHeight >= full - 1,
              "C9: Show all shows every line in place: \(body.debugVisibleHeight)pt of \(full)pt", &ok)
    }

    // MARK: C3, C4

    private static func checkCodeAndATaskOnTheCard(_ ok: inout Bool) {
        print("\n-- a code block with Copy, and a task chip that opens its card (C3, C4) --")
        // Two lines: a one-line block is held taller than its line by its
        // Copy button, so only a longer one shows a last line cut short.
        let code = "swift build -c release\nerror: cannot find 'VegapunkChip' in scope"
        // Escaped as the snapshot's JSON escapes a line break.
        let escaped = code.replacingOccurrences(of: "\n", with: "\\n")
        guard let json = json(lockQuestion: "Build failed for grandline-energy-scout.\\n```\\n\(escaped)\\n```\\nRetry?")
        else {
            fail("fixture: the lock-fix question drifted", &ok)
            return
        }
        let board = NSPasteboard(name: NSPasteboard.Name("fm.selftest.vegapunk-code.\(getpid())"))
        board.clearContents()
        HelmCommandBlock.pasteboardOverrideForTests = board
        defer {
            HelmCommandBlock.pasteboardOverrideForTests = nil
            board.releaseGlobally()
        }
        let harness = Harness(json: json)
        defer { harness.close() }
        let card = harness.card, page = harness.page
        guard harness.press(row: lockQuestionRow) else {
            fail("the crew question's row could not be picked", &ok)
            return
        }
        harness.settle()
        let blocks = card.bodyText.debugCodeBlocks
        check((blocks.first?.frame.height ?? 0) > VegapunkChip.height + VegapunkCodeBlock.lineHeight,
              "fixture: the block is taller than its Copy button, so its lines set its height", &ok)
        check(blocks.count == 1 && blocks.first?.code == code && blocks.first?.debugText == code
                && blocks.first?.superview != nil && (blocks.first?.frame.height ?? 0) > 0
                && blocks.first?.debugClipped == false,
              "C4: the fenced lines are one code block in the body, drawn: \(blocks.map(\.code)) under "
                + "\(card.debugHeadline.debugDescription) / \(card.bodyText.writtenText.debugDescription)", &ok)
        check((blocks.first?.debugCopyTop ?? -1) >= 0 && (blocks.first?.debugCopyTop ?? -1) <= VegapunkCodeBlock.inset.top,
              "C4: its Copy sits at the block's top right: \(blocks.first?.debugCopyTop ?? -1)pt from the top", &ok)
        blocks.first?.copyButton.performClick(nil)
        check(board.string(forType: .string) == code, "C4: its Copy copies the code whole", &ok)
        let task = card.headlineText.chips.first { $0.model.kind == .task }
        check(task?.model.value == "grandline-energy-scout" && task?.mainButton != nil
                && task?.debugCutShort.isEmpty == true,
              "C3: another task named in the words is a chip that opens its card, its id drawn whole: "
                + "\(task?.debugCutShort ?? [])", &ok)
        task?.mainButton?.performClick(nil)
        harness.settle()
        let opened = page.debugSelectedID.flatMap { page.debugDesk.row(id: $0) }
        check(opened?.taskID == "grandline-energy-scout",
              "C3: the task chip opens that task on the page: \(page.debugSelectedID ?? "nothing")", &ok)
    }

    /// TextKit 2 lays a text view out only inside its viewport, which is the
    /// visible rect plus the area prepared for scrolling. Words taller than
    /// their scroll view keep a chip far below the fold, and that chip must
    /// still have its view, or Tab and VoiceOver never reach it (C1, C13).
    private static func checkAChipBelowTheFold(_ ok: inout Bool) {
        print("\n-- a chip far below the scroll view's fold still has its view (C1, C13) --")
        let window = OffScreenProbe.window(width: 480, height: 160)
        defer { window.close() }
        guard let content = window.contentView else { return fail("the window has no content view", &ok) }
        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        let words = VegapunkRichText()
        document.addSubview(words)
        content.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            words.topAnchor.constraint(equalTo: document.topAnchor),
            words.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: HelmMetrics.s3),
            words.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -HelmMetrics.s3),
            words.bottomAnchor.constraint(equalTo: document.bottomAnchor),
        ])
        words.availableWidth = 400
        let filler = String(repeating: "A sentence with nothing in it to make a chip of. ", count: 80)
        words.set(filler + "The board is at http://127.0.0.1:4387/session/40124d7389a935ca.",
                  context: VegapunkScanContext(), style: .body)
        content.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        VegapunkSnapshotSelfTest.spin(for: 0.2)

        let shown = scroll.contentView.documentVisibleRect
        check(words.chips.count == 1 && words.frame.height > shown.height * 4,
              "fixture: one chip (\(words.chips.count)), at the end of words \(words.frame.height)pt tall under a "
                + "\(shown.height)pt scroll view", &ok)
        // The mechanism: the viewport is the whole block. macOS 27 keeps a
        // chip's view past the fold even when the viewport stops at the fold,
        // where the macOS 26 prototype did not, so the chip's view alone
        // cannot fail on this Mac.
        let texts = words.debugTextViews
        let viewports = texts.map { $0.textLayoutManager?.textViewportLayoutController.viewportBounds ?? .null }
        check(!texts.isEmpty && zip(viewports, texts).allSatisfy { $0.contains($1.bounds) },
              "C1: the words' viewport is the whole block, not the \(shown.height)pt the scroll view shows: "
                + "\(viewports) for \(texts.map(\.bounds))", &ok)
        // While a scroll view scrolls, AppKit asks a view to prepare only
        // around what shows. The block keeps all of itself prepared.
        for text in texts {
            text.prepareContent(in: text.visibleRect)
            text.textLayoutManager?.textViewportLayoutController.layoutViewport()
        }
        let scrolled = texts.map { $0.textLayoutManager?.textViewportLayoutController.viewportBounds ?? .null }
        check(!texts.isEmpty && zip(scrolled, texts).allSatisfy { $0.contains($1.bounds) },
              "C1: and stays whole when AppKit prepares only what shows, as it does while scrolling: "
                + "\(scrolled)", &ok)
        guard let chip = words.chips.first else { return }
        check(chip.window === window && !chip.frame.isEmpty,
              "C1: a chip far below the fold still has its view, so Tab and VoiceOver reach it: "
                + "in the window \(chip.window === window), \(chip.frame)", &ok)
        check(chip.window == nil || scroll.contentView.convert(chip.bounds, from: chip).minY > shown.maxY,
              "fixture: that chip sits below what the scroll view shows", &ok)
    }

    // MARK: C6, C7, C10

    private static func checkTheDetailsRows(_ ok: inout Bool) {
        print("\n-- Details as rows with Copy (C6, C7, C10) --")
        let board = NSPasteboard(name: NSPasteboard.Name("fm.selftest.vegapunk-details.\(getpid())"))
        board.clearContents()
        HelmCommandBlock.pasteboardOverrideForTests = board
        defer {
            HelmCommandBlock.pasteboardOverrideForTests = nil
            board.releaseGlobally()
        }
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON)
        defer { harness.close() }
        let window = harness.window, detail = harness.page.debugDetail
        guard harness.press(row: lockQuestionRow) else {
            fail("the crew question's row could not be picked", &ok)
            return
        }
        harness.settle()
        let rows = Dictionary(detail.factRows.map { ($0.fact.label, $0) }, uniquingKeysWith: { first, _ in first })
        check(rows["Crewmate"]?.debugShown == "Ship \u{00B7} claude" && rows["Kind"] == nil && rows["Harness"] == nil,
              "C7: one Crewmate row: \(rows["Crewmate"]?.debugShown ?? "none")", &ok)
        check(rows["Crew state"]?.debugHairline == true && rows["Key"]?.debugHairline == false,
              "C7: a hairline where the crewmate's facts start", &ok)
        // Rows that show an entry and rows that show words, so a floor the
        // hidden column kept would show as a difference.
        check(rows["Asked as"]?.entry.isHidden == false && rows["Crew state"]?.entry.isHidden == true,
              "fixture: the rows show both an entry and plain words", &ok)
        let padding = detail.factRows.map { "\($0.fact.label) \($0.debugPadding)" }
        check(detail.factRows.allSatisfy {
                  abs($0.debugPadding.top - VegapunkFactRow.rowPadding) < 0.5
                      && abs($0.debugPadding.bottom - VegapunkFactRow.rowPadding) < 0.5 },
              "C7: every row has the same room above and below the words it shows, so the hairline sits "
                + "halfway between the groups: \(padding)", &ok)
        let offsets = detail.factRows.map { "\($0.fact.label) \($0.debugLabelOffset)" }
        check(detail.factRows.allSatisfy { abs($0.debugLabelOffset) <= 1 },
              "C7: each label sits level with its value's first line, beside words, a chip or an entry: "
                + "\(offsets)", &ok)
        check(rows["Observed"]?.debugShown.hasSuffix("\u{00B7} fresh") == true
                && rows["Observed"]?.debugShown.contains("(fresh)") == false,
              "C10: a time reads against the page's clock: \(rows["Observed"]?.debugShown ?? "none")", &ok)
        let status = rows["Last status"]
        check(status?.entry.isHidden == false && status?.entry.debugKey == "lock-copy"
                && status?.entry.debugWords == VegapunkStatusEntry.echoWords,
              "C6: the last status is an entry, its key a chip, and words the question already says are not "
                + "repeated: \(status?.entry.debugWords ?? "none")", &ok)
        let written = status?.fact.value ?? ""
        check(written.hasPrefix("needs-decision") && written != status?.entry.shownWords,
              "fixture: the status line as written is not the words the entry shows", &ok)
        board.clearContents()
        status?.entry.debugCopyLine()
        check(board.string(forType: .string) == written,
              "C6: Copy line copies the line exactly as firstmate wrote it: "
                + "\(board.string(forType: .string) ?? "nil")", &ok)
        let fold = detail.debugRawLineFold
        check(fold?.isOpen == false && fold?.title.hasPrefix(VegapunkDetailView.rawLineTitle) == true
                && fold?.output.isEmpty == false,
              "C7: the backlog line waits in a closed fold: \(fold?.title ?? "none")", &ok)
        fold?.debugToggle()
        harness.settle()
        check(fold?.isOpen == true && fold?.debugBlock?.debugText == fold?.output
                && fold?.debugBlock?.debugClipped == false,
              "C7: and opens on the line as the backlog holds it, whole", &ok)
        fold?.debugToggle()
        harness.settle()
        // Copy shows on pointing, keeps its place, and copies the value.
        guard let state = rows["Crew state"], let key = rows["Key"] else {
            fail("the Crew state or Key row is missing", &ok)
            return
        }
        let stateWords = "Parked \u{00B7} from the status log"
        let width = state.copyButton.frame.width
        check(!state.debugCopyVisible && width > 0, "C7: Copy waits, and keeps its width while it waits", &ok)
        state.debugHover(true)
        check(state.debugCopyVisible && state.copyButton.frame.width == width,
              "C7: Copy shows while the row is pointed at, and nothing moves", &ok)
        state.copyButton.performClick(nil)
        check(board.string(forType: .string) == stateWords,
              "C7: Copy copies the row's value: \(board.string(forType: .string) ?? "nil")", &ok)
        state.debugHover(false)
        check(!state.debugCopyVisible, "C7: and hides again when the pointer leaves", &ok)
        board.clearContents()
        check(window.makeFirstResponder(state) && state.debugCopyVisible,
              "C7: Copy shows while the row has the focus", &ok)
        _ = window.firstResponder?.tryToPerform(#selector(NSText.copy(_:)), with: nil)
        check(board.string(forType: .string) == stateWords,
              "C7: ⌘C on the focused row copies its value: \(board.string(forType: .string) ?? "nil")", &ok)
        window.makeFirstResponder(harness.card)
        check(!state.debugCopyVisible, "C7: and hides when the focus moves on", &ok)
        check(state.copyButton.accessibilityLabelOverride == "Copy Crew state",
              "C7: VoiceOver names what Copy copies", &ok)
        // A value that is one chip has the chip's own Copy, and no second.
        key.debugHover(true)
        check(!key.debugCopyVisible, "C7: a value that is one chip shows no second Copy beside the chip's own", &ok)
        key.debugHover(false)
        board.clearContents()
        _ = window.makeFirstResponder(key)
        _ = window.firstResponder?.tryToPerform(#selector(NSText.copy(_:)), with: nil)
        check(board.string(forType: .string) == "lock-copy",
              "C7: and ⌘C on the focused row still copies the chip's value: "
                + "\(board.string(forType: .string) ?? "nil")", &ok)
        window.makeFirstResponder(harness.card)
    }

    // MARK: 15 - a read that changes nothing draws nothing (FA-PF-01)

    /// FA-PF-01: every fleet read used to draw the whole page again, twice,
    /// and build every row of both cards from scratch, so a row holding the
    /// keyboard lost it on each read. Now a read that changes nothing the
    /// page draws is skipped, and a read that does change something keeps
    /// every row whose id is still there.
    private static func checkAReadThatChangesNothingDrawsNothing(_ ok: inout Bool) {
        print("\n-- a read that changes nothing draws nothing, and a row keeps its focus (FA-PF-01) --")
        guard let rewordedJSON = json(lockQuestion: "Should the lock screen say Locked, or nothing at all?") else {
            fail("fixture: the lock question's words are not in the snapshot fixture", &ok)
            return
        }
        let harness = Harness(json: VegapunkSnapshotSelfTest.fullJSON, opensFirstCall: false)
        defer { harness.close() }
        let page = harness.page, window = harness.window
        func land(_ json: String) {
            let index = harness.snapshots.invocations.count
            page.debugRefreshButton.performClick(nil)
            VegapunkSnapshotSelfTest.spin { harness.snapshots.invocations.count > index }
            harness.snapshots.complete(index, with: VegapunkSnapshotSelfTest.exited(json))
            VegapunkSnapshotSelfTest.spin { !harness.source.isReading }
            harness.settle()
        }
        let cards = page.debugRail.cards
        guard let decisions = cards.first(where: { $0.queue.debugRow("hold:\(palette)") != nil }),
              let tasks = cards.first(where: { $0 !== decisions }),
              harness.open(decisions), harness.open(tasks),
              let taskID = tasks.queue.debugRowIDs.first,
              let held = decisions.queue.debugRow("hold:\(palette)"),
              let question = decisions.queue.debugRow(lockQuestionRow),
              let task = tasks.queue.debugRow(taskID),
              let surface = firstSubview(of: HoverHighlightView.self, in: held),
              window.makeFirstResponder(surface) else {
            fail("fixture: the two cards, the held call's row and a task row could not be found and focused", &ok)
            return
        }
        let questionTitle = question.debugTitle
        let rendersBefore = page.debugRenders
        let builtBefore = VegapunkDateFormats.shared.debugBuilt

        land(VegapunkSnapshotSelfTest.fullJSON)
        check(harness.snapshots.invocations.count >= 2 && page.debugDesk.status == .shown,
              "fixture: a second read of the same fleet ran and landed", &ok)
        check(page.debugRenders == rendersBefore,
              "FA-PF-01: a read that changes nothing does not draw the page again: "
                + "\(page.debugRenders - rendersBefore) draws", &ok)
        check(VegapunkDateFormats.shared.debugBuilt == builtBefore,
              "FA-PF-01: and builds no date formatter, as the first read already built every one it needs: "
                + "\(VegapunkDateFormats.shared.debugBuilt - builtBefore) built", &ok)

        land(rewordedJSON)
        check(page.debugRenders > rendersBefore
                && decisions.queue.debugRow(lockQuestionRow)?.debugTitle != questionTitle,
              "fixture: a read that rewords the lock question draws the page, and the question's row says the new "
                + "words: \(decisions.queue.debugRow(lockQuestionRow)?.debugTitle ?? "none")", &ok)
        check(decisions.queue.debugRow(lockQuestionRow) === question,
              "FA-PF-01: the reworded row is the same row, updated in place", &ok)
        check(decisions.queue.debugRow("hold:\(palette)") === held && tasks.queue.debugRow(taskID) === task,
              "FA-PF-01: every other row keeps its view, in the same list and in the other card", &ok)
        check(window.firstResponder === surface,
              "FA-PF-01: and the held call's row keeps the keyboard across the read: "
                + "\(window.firstResponder.map { String(describing: type(of: $0)) } ?? "none")", &ok)
    }
}

#endif
