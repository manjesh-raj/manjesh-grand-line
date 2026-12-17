// Grand Line - native macOS app.
//
// Vegapunk, Phase 1: the card model, headless (`FM_RUN_VEGAPUNK_CARD_TESTS`).
// The writes are `VegapunkActionsSelfTest`, the drafts
// `VegapunkStoreSelfTest`, and the card's keys in a real window
// `VegapunkCardViewSelfTest`.
//
// What it pins:
//
//  1. **The kind rule**, Infinitary's: no actions is a note, Grand Line's own
//     card is an attention, anything else with actions is a decision. A card
//     that loses its buttons reads as a note. The stamps and themed lines.
//  2. **The keys**: ⌘1 is the default (the last button), ⌘2 to ⌘4 the
//     others from right to left.
//  3. **The cards on the desk**, from the real-shaped fixture: a held call
//     (closes), a held work item (releases), a call with no reason (cannot be
//     put aside), a crew question, an attention, a landing, and the rows that
//     keep the read-only detail.
//  4. **The option parser**, on synthetic reasons only (this repository is
//     public): lettered runs in both styles, two questions, the marks, and
//     every shape it must leave as free text.
//  5. **The count line**, Infinitary's `answersLine`.
//  6. **The answer's words**: never only a letter, bytes not characters, the
//     default named, "Something else" asking for words.
//  7. **You asked**: the brief's quoted words, the slug guard, the caps, and
//     the source reading them off the main thread into the snapshot.
//  8. **The default gate**: off in a fresh preference domain, the lock before
//     the setting, and the Settings row that turns it on.
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

enum VegapunkCardSelfTest {

    static func run() -> Bool {
        var ok = true
        for each in [checkTheKindRule, checkTheKeys, checkTheCardsOnTheDesk, checkACallWithNoReason,
                     checkTheOptionParser, checkTheCountLine, checkTheAnswerWords, checkYouAsked,
                     checkTheBriefReader, checkTheSourceReadsYouAsked, checkTheDefaultGate, checkTheSettingsRow,
                     checkTheFooterFlows, checkCommandsWrapAtSpaces] {
            var caseOK = true
            each(&caseOK)
            ok = ok && caseOK
        }
        print(ok ? "VegapunkCardSelfTest: all checks passed" : "VegapunkCardSelfTest: FAILED")
        return ok
    }

    private static let readAt = Date(timeIntervalSince1970: 1_797_502_000)

    static func makeDesk(_ snapshot: VegapunkFleetSnapshot) -> VegapunkDesk {
        VegapunkDeskModel.desk(from: .read(snapshot, at: readAt), clock: { _ in "10:06" })
    }

    private static func card(_ desk: VegapunkDesk, _ id: String) -> VegapunkCard? { desk.row(id: id)?.card }

    // MARK: 1 - the kind rule

    private static func checkTheKindRule(_ ok: inout Bool) {
        print("\n-- the kind follows what a card carries --")
        let table: [(VegapunkCardAuthor, Int, VegapunkCardKind)] = [
            (.firstmate, 0, .note), (.crewmate, 0, .note), (.grandLine, 0, .note),
            (.firstmate, 2, .decision), (.crewmate, 1, .decision), (.grandLine, 2, .attention),
        ]
        for (author, count, kind) in table {
            check(VegapunkCard.kind(author: author, actionCount: count) == kind,
                  "\(author) with \(count) action(s) is a card stamped \(kind.stamp)", &ok)
        }
        let held = sample(actions: [.init(role: .answer, title: "Send the answer")])
        let stripped = sample(actions: [])
        check(held.kind == .decision && stripped.kind == .note,
              "the same card without its buttons reads as a note: \(held.kind), \(stripped.kind)", &ok)
        check(VegapunkCardKind.allCases.map(\.stamp) == ["Decision", "Note", "Attention"]
                && VegapunkCardKind.allCases.map(\.themedLine)
                    == ["Captain\u{2019}s call", "Ship\u{2019}s log", "Signal flag"],
              "the stamps and their themed lines", &ok)
    }

    static func sample(actions: [VegapunkCardAction], questions: [VegapunkQuestion] = [],
                       taskID: String = "sample-call", body: String? = "A sample reason") -> VegapunkCard {
        VegapunkCard(id: "hold:\(taskID)", taskID: taskID, author: .firstmate, authorWords: "firstmate",
                     headline: "A sample call", youAsked: nil, body: body, questions: questions, actions: actions,
                     releases: false, holdReason: body, closing: nil)
    }

    // MARK: 2 - the keys

    private static func checkTheKeys(_ ok: inout Bool) {
        print("\n-- ⌘1 is the default, the others from right to left --")
        let two = sample(actions: [.init(role: .putAside, title: "Put aside"), .init(role: .answer, title: "Send")])
        check(two.key(ofActionAt: 1) == 1 && two.key(ofActionAt: 0) == 2,
              "the last button is ⌘1 and the one before it ⌘2", &ok)
        check(two.actionIndex(forKey: 1) == 1 && two.actionIndex(forKey: 2) == 0 && two.actionIndex(forKey: 3) == nil
                && two.actionIndex(forKey: 0) == nil,
              "⌘1 presses the last, ⌘2 the first, ⌘3 nothing", &ok)
        let five = sample(actions: (0..<5).map { .init(role: .openCrew, title: "B\($0)") })
        check(five.key(ofActionAt: 0) == nil && five.key(ofActionAt: 1) == 4 && five.actionIndex(forKey: 4) == 1,
              "a fifth button has no key: keys stop at ⌘\(VegapunkCard.maximumKey)", &ok)
    }

    // MARK: 3 - the cards on the desk

    private static func checkTheCardsOnTheDesk(_ ok: inout Bool) {
        print("\n-- the cards on the desk --")
        guard let snapshot = VegapunkSnapshotSelfTest.fullSnapshot() else {
            fail("the real-shaped fixture did not decode", &ok)
            return
        }
        let desk = makeDesk(snapshot)
        let reason = "Pick A or B for the palette. A keeps the blue hour, B goes warm."
        if let call = card(desk, "hold:grandline-palette-call") {
            check(call.kind == .decision && call.author == .firstmate && call.headline == "Pick the palette for the lock screen"
                    && call.stampDetail == "grandline-palette-call \u{00B7} firstmate" && call.body == reason,
                  "the held call is a decision from firstmate, in its own words: \(call.headline)", &ok)
            check(call.actions.map(\.title) == ["Put aside", "Send the answer"] && call.takesAnswer
                    && call.holdReason == reason,
                  "it answers, and puts aside with its own reason: \(call.actions.map(\.title))", &ok)
            check(!call.releases && call.closing?.contains("closes this call") == true,
                  "a question firstmate minted closes when answered: \(String(describing: call.closing))", &ok)
            check(call.questions.isEmpty, "\"Pick A or B\" in prose is free text, not options", &ok)
            check(card(desk, "queued:grandline-palette-call")?.draftKey == call.draftKey
                    && call.draftKey == "call:grandline-palette-call",
                  "the call's two rows keep one draft: \(call.draftKey)", &ok)
        } else {
            fail("the held call has no card", &ok)
        }
        if let widget = card(desk, "queued:grandline-widget-call") {
            check(widget.kind == .decision && widget.releases
                    && widget.closing?.contains("lifts the hold") == true
                    && widget.actions.map(\.role) == [.putAside, .answer],
                  "a held work item (kind ship) is released, not closed: \(String(describing: widget.closing))", &ok)
        } else {
            fail("the dated hold has no card", &ok)
        }
        for id in ["queued:grandline-old-call", "queued:grandline-gated-call"] {
            check(card(desk, id)?.kind == .decision, "\(id) is a call the captain can answer early", &ok)
        }
        if let ask = card(desk, "question:grandline-lock-fix:lock-copy") {
            check(ask.kind == .decision && ask.author == .crewmate && ask.authorWords == "claude"
                    && ask.actions.map(\.role) == [.openCrew] && !ask.takesAnswer,
                  "a crew question is the crewmate's decision, answered in Crew: \(ask.actions.map(\.title))", &ok)
        } else {
            fail("the crew question has no card", &ok)
        }
        if let look = card(desk, "attention:grandline-unknown-lane") {
            check(look.kind == .attention && look.authorWords == "Grand Line"
                    && look.actions.map(\.role) == [.openCrew, .readAgain]
                    && look.body == "worktree gone (torn down?)",
                  "an attention is Grand Line's own, and reads the state again: \(look.actions.map(\.title))", &ok)
        } else {
            fail("the attention has no card", &ok)
        }
        if let landed = card(desk, "landed:grandline-whiteboard-sync") {
            check(landed.kind == .note && landed.actions.isEmpty && landed.body?.hasPrefix("Merged") == true,
                  "a landing is a note with nothing to press: \(String(describing: landed.body))", &ok)
        } else {
            fail("the landing has no card", &ok)
        }
        for id in ["flight:grandline-energy-scout", "queued:grandline-next-feature", "queued:row-10"] {
            check(desk.row(id: id) != nil && card(desk, id) == nil, "\(id) keeps the read-only detail", &ok)
        }
    }

    private static func checkACallWithNoReason(_ ok: inout Bool) {
        print("\n-- a call with no reason cannot be put aside --")
        guard var snapshot = VegapunkSnapshotSelfTest.fullSnapshot(),
              let index = snapshot.backlog.records.firstIndex(where: { $0.id == "grandline-palette-call" }) else {
            fail("the fixture has no palette call", &ok)
            return
        }
        snapshot.backlog.records[index].holdReason = nil
        guard let call = card(makeDesk(snapshot), "hold:grandline-palette-call") else {
            fail("the call with no reason has no card", &ok)
            return
        }
        check(call.actions.map(\.role) == [.answer] && call.holdReason == nil
                && call.closing?.contains("cannot be put aside") == true,
              "it answers, says why it cannot be put aside: \(String(describing: call.closing))", &ok)
    }

    // MARK: 4 - the option parser

    private static func checkTheOptionParser(_ ok: inout Bool) {
        print("\n-- the option parser, on synthetic reasons --")
        let one = VegapunkOptionParser.questions(
            in: "Which palette should the lock screen use? Options: (a) keep the blue hour (recommended), (b) go warm.")
        check(one.count == 1 && one.first?.prompt == "Which palette should the lock screen use?"
                && one.first?.options.map(\.words) == ["keep the blue hour", "go warm"]
                && one.first?.options.map(\.letter) == ["a", "b"]
                && one.first?.options.map(\.isRecommended) == [true, false]
                && one.first?.proposedIndex == 0 && one.first?.isRequired == true,
              "parenthesised options, the mark lifted out: \(one)", &ok)

        let bare = VegapunkOptionParser.questions(in: "a) ship it now b) wait for review")
        check(bare.count == 1 && bare.first?.prompt == nil
                && bare.first?.options.map(\.words) == ["ship it now", "wait for review"],
              "bare a) b) options with no prompt: \(bare)", &ok)

        let two = VegapunkOptionParser.questions(
            in: "Name: (a) Lamp (b) Beacon. Colour: (a) blue (default) (b) amber")
        check(two.count == 2 && two.map(\.prompt) == ["Name", "Colour"]
                && two.first?.options.map(\.words) == ["Lamp", "Beacon"]
                && two.last?.options.map(\.words) == ["blue", "amber"]
                && two.last?.defaultIndex == 0 && two.last?.isRequired == false && two.first?.isRequired == true,
              "a new (a) starts the next question, and a default makes it skippable: \(two)", &ok)

        // A numbered question's prompt starts after its own number, so the
        // lead-in before "1)" stays in the body and is not said twice.
        let numbered = VegapunkOptionParser.questions(
            in: "Two questions from the harbour survey. 1) The north buoy is painted grey. Options: (a) paint it "
                + "red (recommended), (b) keep it grey. 2) The tide table covers one week only. Options: (a) extend "
                + "it to a month, (b) keep a week.")
        check(numbered.map(\.prompt) == ["The north buoy is painted grey.", "The tide table covers one week only."]
                && numbered.map { $0.options.map(\.words) } == [["paint it red", "keep it grey"],
                                                                 ["extend it to a month", "keep a week"]],
              "each numbered question asks from its own number: \(numbered.map(\.prompt))", &ok)

        let freeText = [
            "Pick A or B for the palette. A keeps the blue hour, B goes warm.",
            "(a) only one option",
            "(a) one (c) three",
            "(a) one b) two",
            "1) one 2) two",
            "Use the plan (as written) or not",
            "(a) " + String(repeating: "long words ", count: 45) + "(b) short",
        ]
        for reason in freeText {
            let parsed = VegapunkOptionParser.questions(in: reason)
            check(parsed.isEmpty, "free text, not options: \"\(reason.prefix(40))\" gave \(parsed.count)", &ok)
        }
    }

    // MARK: 5 - the count line

    static let required = VegapunkQuestion(prompt: "Which palette?", options: [
        VegapunkOption(letter: "a", words: "keep the blue hour", isRecommended: true, isDefault: false),
        VegapunkOption(letter: "b", words: "go warm", isRecommended: false, isDefault: false),
    ])
    static let skippable = VegapunkQuestion(prompt: "Colour", options: [
        VegapunkOption(letter: "a", words: "blue", isRecommended: false, isDefault: true),
        VegapunkOption(letter: "b", words: "amber", isRecommended: false, isDefault: false),
    ])

    private static func checkTheCountLine(_ ok: inout Bool) {
        print("\n-- the count line (Infinitary's answersLine) --")
        func line(_ questions: [VegapunkQuestion], _ picks: [Int: VegapunkPick]) -> String? {
            VegapunkAnswers.line(VegapunkAnswers.count(questions, picks: picks))
        }
        let cases: [([VegapunkQuestion], [Int: VegapunkPick], String?)] = [
            ([], [:], nil),
            ([required, required], [:], "2 to answer"),
            ([required, required], [0: .option(0)], "1 to answer"),
            ([required, required], [0: .option(0), 1: .option(0)], "2 of 2 picked"),
            ([required, skippable], [0: .option(0)], "1 of 2 picked \u{00B7} 1 default"),
            ([skippable, skippable], [:], "0 of 2 picked \u{00B7} 2 defaults"),
            ([required, skippable], [0: .option(1)], "1 of 2 picked \u{00B7} 1 default \u{00B7} 1 changed"),
            ([required], [0: .instead], "1 of 1 picked \u{00B7} 1 changed"),
            ([required, required], [1: .option(1)], "1 to answer \u{00B7} 1 changed"),
        ]
        for (questions, picks, expected) in cases {
            let got = line(questions, picks)
            check(got == expected, "\(questions.count) questions, picks \(picks): \(String(describing: got))", &ok)
        }
    }

    // MARK: 6 - the answer's words

    private static func checkTheAnswerWords(_ ok: inout Bool) {
        print("\n-- the answer is words, never only a letter --")
        func state(_ questions: [VegapunkQuestion], _ picks: [Int: VegapunkPick] = [:], _ reply: String = "")
            -> VegapunkAnswers.State { VegapunkAnswers.state(questions, picks: picks, reply: reply) }
        check(state([]) == .needsWords && state([], [:], "   \n") == .needsWords,
              "a free-text call with no words waits for them", &ok)
        for letter in ["B", "(b)", "b.", "b)", " 2 "] {
            check(state([], [:], letter) == .onlyALetter, "\"\(letter)\" alone is only an option letter", &ok)
        }
        check(state([], [:], "B goes warm") == .ready(words: "B goes warm"), "words in a sentence are an answer", &ok)
        check(state([required]) == .questionOpen(index: 0, of: 1), "a required question with no pick is open", &ok)
        check(state([skippable, required]) == .questionOpen(index: 1, of: 2), "the first open one is named", &ok)
        check(VegapunkActions.words(for: .questionOpen(index: 0, of: 1)) == "Pick an answer first."
                && VegapunkActions.words(for: .questionOpen(index: 1, of: 2))
                    == "Question 2 has no answer yet. Pick one first.",
              "a card with one question does not number it", &ok)
        check(state([required], [0: .option(1)]) == .ready(words: "Which palette? (b) go warm"),
              "a pick sends its question and its option's own words", &ok)
        check(state([required], [0: .instead]) == .needsWords,
              "Something else with no words waits for them", &ok)
        check(state([required], [0: .instead], "neither, try teal")
                == .ready(words: "Which palette? something else, in the words below\n\nneither, try teal"),
              "and sends them under the question", &ok)
        check(state([skippable]) == .ready(words: "Colour: (a) blue, the default"),
              "a skipped question sends its default, named as one", &ok)
        check(state([required, skippable], [0: .option(0)], "ship it")
                == .ready(words: "Which palette? (a) keep the blue hour\nColour: (a) blue, the default\n\nship it"),
              "one line a question, then the reply after a blank line", &ok)
        let ascii = String(repeating: "x", count: VegapunkAnswers.maximumBytes + 8)
        check(state([], [:], ascii) == .tooLong(bytes: VegapunkAnswers.maximumBytes + 8),
              "over 8192 bytes is too long", &ok)
        // Discriminating: 3000 characters, under the limit as characters and
        // over it as bytes, so a check on `count` would pass it.
        let euros = String(repeating: "\u{20AC}", count: 3000)
        check(euros.count < VegapunkAnswers.maximumBytes && state([], [:], euros) == .tooLong(bytes: 9000),
              "the limit is bytes, not characters: \(state([], [:], euros))", &ok)
        let exact = String(repeating: "y", count: VegapunkAnswers.maximumBytes)
        check(state([], [:], exact) == .ready(words: exact), "exactly 8192 bytes is still an answer", &ok)
    }

    // MARK: 7 - you asked

    private static func brief(_ words: String, quote: (String, String) = ("\"", "\"")) -> String {
        """
        # A task

        ## Captain's intent

        The captain's words: \(quote.0)\(words)\(quote.1)

        Something firstmate added.

        ## Goal

        The captain's words: "not this one"
        """
    }

    private static func checkYouAsked(_ ok: inout Bool) {
        print("\n-- You asked: the brief's quoted words --")
        check(VegapunkBrief.youAsked(fromBrief: brief("make the lock screen a lighthouse"))
                == "make the lock screen a lighthouse", "straight quotes", &ok)
        check(VegapunkBrief.youAsked(fromBrief: brief("keep it  calm\n and quiet", quote: ("\u{201C}", "\u{201D}")))
                == "keep it calm and quiet", "curly quotes, whitespace folded", &ok)
        let curlyHeading = "## Captain\u{2019}s intent\n\nThe captain\u{2019}s words: \"a curly heading\"\n"
        check(VegapunkBrief.youAsked(fromBrief: curlyHeading) == "a curly heading", "a curly apostrophe", &ok)
        check(VegapunkBrief.youAsked(fromBrief: "## Goal\n\nThe captain's words: \"elsewhere\"\n") == nil,
              "only the Captain's intent section counts", &ok)
        check(VegapunkBrief.youAsked(fromBrief: "## Captain's intent\n\nMake it better.\n") == nil,
              "no quoted words, no line: the words must really be the captain's", &ok)
        check(VegapunkBrief.youAsked(fromBrief: "## Captain's intent\n\nThe captain's words: \"never closed\n") == nil,
              "an unclosed quote is no line", &ok)
        let long = String(repeating: "word ", count: 200)
        let capped = VegapunkBrief.youAsked(fromBrief: brief(long)) ?? ""
        check(capped.count == VegapunkBrief.maximumLength && capped.hasSuffix("\u{2026}"),
              "a long ask is capped at \(VegapunkBrief.maximumLength): \(capped.count)", &ok)
    }

    private static func checkTheBriefReader(_ ok: inout Bool) {
        print("\n-- the brief reader: slugs only, and bounded --")
        let home = VegapunkSnapshotSelfTest.makeHome(script: nil)
        defer { VegapunkSnapshotSelfTest.remove(home) }
        func put(_ path: String, _ text: String) {
            let url = home.appendingPathComponent(path)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: url)
        }
        put("data/t1/brief.md", brief("the first ask"))
        put("data/t2/brief.md", "## Captain's intent\n\nNo quote here.\n")
        // A brief one level above `data/`, which an id of "../outside" names.
        put("outside/brief.md", brief("must never be read"))
        check(FileManager.default.fileExists(atPath: VegapunkBrief.path(home: home, taskID: "../outside").path),
              "fixture: the escaping id really names a readable brief", &ok)
        let found = VegapunkBrief.youAsked(home: home, taskIDs: ["t1", "t2", "../outside", "missing", "t1"])
        check(found == ["t1": "the first ask"], "only a slug is read: \(found)", &ok)

        // The read limit: an intent past 64 KB is not reached.
        let padding = String(repeating: "x", count: VegapunkBrief.readLimit + 10)
        put("data/far/brief.md", "# Pad\n\(padding)\n" + brief("too far down"))
        put("data/near/brief.md", brief("near the top") + "\n\(padding)\n")
        let bounded = VegapunkBrief.youAsked(home: home, taskIDs: ["far", "near"])
        check(bounded == ["near": "near the top"], "a brief is read to \(VegapunkBrief.readLimit) bytes: \(bounded)", &ok)

        // The count limit.
        var ids: [String] = []
        for index in 0...VegapunkBrief.maximumBriefs {
            let id = "many-\(index)"
            put("data/\(id)/brief.md", brief("ask \(index)"))
            ids.append(id)
        }
        let many = VegapunkBrief.youAsked(home: home, taskIDs: ids)
        check(many.count == VegapunkBrief.maximumBriefs && many["many-\(VegapunkBrief.maximumBriefs)"] == nil,
              "at most \(VegapunkBrief.maximumBriefs) briefs a reading: \(many.count)", &ok)
    }

    private static func checkTheSourceReadsYouAsked(_ ok: inout Bool) {
        print("\n-- the source reads You asked off the main thread, into the snapshot --")
        let home = VegapunkSnapshotSelfTest.makeHome(script: VegapunkSnapshotSelfTest.successScript)
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let url = VegapunkBrief.path(home: home, taskID: "grandline-palette-call")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(brief("a calmer lock screen").utf8).write(to: url)
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: VegapunkSnapshotSelfTest.quick)
        source.refresh()
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited(VegapunkSnapshotSelfTest.fullJSON))
        VegapunkSnapshotSelfTest.spin { !source.isReading }
        guard case .read(let snapshot, _) = source.reading else {
            fail("the source did not read the fixture: \(source.reading)", &ok)
            return
        }
        check(snapshot.youAsked == ["grandline-palette-call": "a calmer lock screen"],
              "the snapshot carries the brief's words: \(snapshot.youAsked)", &ok)
        let held = card(makeDesk(snapshot), "hold:grandline-palette-call")
        check(held?.youAsked == "a calmer lock screen" && card(makeDesk(snapshot), "question:grandline-lock-fix:lock-copy")?
                .youAsked == nil,
              "and the call's card shows them, where no brief has none", &ok)
        check(VegapunkDeskModel.cardTaskIDs(in: snapshot).first == "grandline-palette-call"
                && VegapunkDeskModel.cardTaskIDs(in: snapshot).contains("grandline-unknown-lane")
                && !VegapunkDeskModel.cardTaskIDs(in: snapshot).contains("grandline-energy-scout"),
              "briefs are read for the cards only, holds first: \(VegapunkDeskModel.cardTaskIDs(in: snapshot))", &ok)
    }

    // MARK: 8 - the default gate

    private static func checkTheDefaultGate(_ ok: inout Bool) {
        print("\n-- answering is off until the captain turns it on, and the lock comes first --")
        let wasLocked = AppLockGate.shared.isLocked
        let wasOn = AppSettings.shared.vegapunkAnswersCalls
        defer {
            AppLockGate.shared.setLocked(wasLocked)
            AppSettings.shared.vegapunkAnswersCalls = wasOn
        }
        // This process's own preference domain starts empty (AppDefaults), so
        // this is the default a new Mac has.
        check(!AppSettings.shared.vegapunkAnswersCalls, "the setting starts off", &ok)
        AppLockGate.shared.setLocked(false)
        check(VegapunkActions.gateRefusal() == .answeringOff, "unlocked, off: refused as off", &ok)
        AppLockGate.shared.setLocked(true)
        AppSettings.shared.vegapunkAnswersCalls = true
        check(VegapunkActions.gateRefusal() == .locked, "locked, on: refused as locked", &ok)
        AppSettings.shared.vegapunkAnswersCalls = false
        check(VegapunkActions.gateRefusal() == .locked, "locked, off: the lock is said first", &ok)
        AppLockGate.shared.setLocked(false)
        AppSettings.shared.vegapunkAnswersCalls = true
        check(VegapunkActions.gateRefusal() == nil, "unlocked, on: open", &ok)
        check(VegapunkActions.Refusal.answeringOff.message.contains(VegapunkActions.settingTitle),
              "the refusal names the setting: \(VegapunkActions.Refusal.answeringOff.message)", &ok)
    }

    private static func checkTheSettingsRow(_ ok: inout Bool) {
        print("\n-- the Settings row that turns it on --")
        let wasOn = AppSettings.shared.vegapunkAnswersCalls
        defer { AppSettings.shared.vegapunkAnswersCalls = wasOn }
        AppSettings.shared.vegapunkAnswersCalls = false
        let settings = SettingsController(hostStore: HostStore(), keyStore: SSHKeyStore(), snippetStore: SnippetStore(),
                                          dictationStore: DictationStore())
        let section = settings.buildVegapunkSection()
        guard let toggle = settings.vegapunkAnswerToggle, let row = section.group.rows.first else {
            fail("the Vegapunk section has no switch", &ok)
            return
        }
        check(row.titleLabel.stringValue == VegapunkActions.settingTitle && !toggle.isOn,
              "the row says what the refusal names, and starts off: \(row.titleLabel.stringValue)", &ok)
        let heard = Heard()
        let token = NotificationCenter.default.addObserver(forName: AppSettings.vegapunkAnswersCallsDidChange,
                                                           object: nil, queue: nil) { _ in heard.add() }
        defer { NotificationCenter.default.removeObserver(token) }
        _ = toggle.accessibilityPerformPress()
        check(AppSettings.shared.vegapunkAnswersCalls && heard.count == 1,
              "the switch turns it on, and the page hears it (\(heard.count))", &ok)
        _ = toggle.accessibilityPerformPress()
        check(!AppSettings.shared.vegapunkAnswersCalls && heard.count == 2, "and off again", &ok)
        let sections = settings.buildSecuritySections()
        check(sections.contains { $0.headingLabel?.stringValue == "Vegapunk" },
              "the Security page carries the Vegapunk section", &ok)
    }

    /// Counts a notification from a `@Sendable` observer block.
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        func add() {
            lock.lock()
            value += 1
            lock.unlock()
        }
    }

    // MARK: 9 - the footer and the commands, as laid out

    /// The footer's flow, as arithmetic on sizes chosen by hand: one row when
    /// it fits, then the count line on a row of its own, then each button on
    /// its own row at one width with the keys in one column, and never a
    /// part placed before the leading edge. The window suite checks the same
    /// on a real card.
    private static func checkTheFooterFlows(_ ok: inout Bool) {
        print("\n-- the footer flows instead of widening the card --")
        let count = NSSize(width: 64, height: 15)
        let keys: [NSSize?] = [NSSize(width: 41, height: 17), NSSize(width: 39, height: 17)]
        let buttons = [NSSize(width: 92, height: 29), NSSize(width: 137, height: 29)]
        func plan(_ width: CGFloat, count: NSSize? = count, keys: [NSSize?] = keys) -> VegapunkCardFooter.Plan {
            VegapunkCardFooter.plan(width: width, count: count, hints: keys, buttons: buttons)
        }
        // One row is 64 + 12 for the count line, then 41 + 4 + 92, 12, and
        // 39 + 4 + 137: 405pt.
        let wide = plan(500)
        check(wide.oneRow && wide.height == 29 && wide.count == NSRect(x: 0, y: 7, width: 64, height: 15)
                && wide.hints == [NSRect(x: 171, y: 6, width: 41, height: 17), NSRect(x: 320, y: 6, width: 39, height: 17)]
                && wide.buttons == [NSRect(x: 216, y: 0, width: 92, height: 29),
                                    NSRect(x: 363, y: 0, width: 137, height: 29)],
              "500pt: one row, the count line leading and the buttons ending at the trailing edge: \(wide)", &ok)
        check(plan(405).oneRow && !plan(404).oneRow, "405pt is exactly one row, and 404pt is not", &ok)
        let together = plan(340)
        check(!together.oneRow && together.height == 52 && together.count == NSRect(x: 0, y: 0, width: 64, height: 15)
                && together.buttons == [NSRect(x: 56, y: 23, width: 92, height: 29),
                                        NSRect(x: 203, y: 23, width: 137, height: 29)],
              "340pt: the count line on a row of its own, the buttons together under it: \(together)", &ok)
        let stacked = plan(250)
        check(!stacked.oneRow && stacked.height == 89
                && stacked.hints == [NSRect(x: 68, y: 29, width: 41, height: 17), NSRect(x: 68, y: 66, width: 39, height: 17)]
                && stacked.buttons == [NSRect(x: 113, y: 23, width: 137, height: 29),
                                       NSRect(x: 113, y: 60, width: 137, height: 29)],
              "250pt: a button per row at one width, the keys in one column at their own widths: \(stacked)", &ok)
        let narrow = plan(150)
        check(narrow.buttons.map(\.width) == [92, 137] && narrow.buttons.allSatisfy { $0.minX >= 0 }
                && narrow.hints.compactMap { $0 }.allSatisfy { $0.minX >= 0 },
              "150pt, narrower than a button and its key: each keeps its width and none starts before the leading "
                + "edge: \(narrow)", &ok)
        let bare = plan(500, count: nil, keys: [nil, keys[1]])
        check(bare.oneRow && bare.count == nil && bare.hints == [nil, NSRect(x: 320, y: 6, width: 39, height: 17)]
                && bare.buttons == [NSRect(x: 216, y: 0, width: 92, height: 29),
                                    NSRect(x: 363, y: 0, width: 137, height: 29)],
              "no count line and a hidden key take no room: \(bare)", &ok)
    }

    /// A wrapped command breaks at a space or after a hyphen, never between
    /// two letters, and no line starts with the space it broke at. Laid out
    /// at a column the commands do not fit, by the same text system the
    /// label draws with.
    private static func checkCommandsWrapAtSpaces(_ ok: inout Bool) {
        print("\n-- a wrapped command keeps its words whole --")
        let lines = [
            VegapunkCommandBox.Line(key: "\u{2318}1",
                                    command: "fm-captain-hold.sh answer grandline-palette-call --decision-file <your answer>"),
            VegapunkCommandBox.Line(key: "\u{2318}2",
                                    command: "fm-captain-hold.sh hold grandline-palette-call --reason <this call's reason> "
                                        + "--until 2026-12-18"),
        ]
        let storage = NSTextStorage(attributedString: VegapunkCommandBox.text(lines, ink: .black, muted: .gray))
        let manager = NSLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: 260, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        manager.ensureLayout(for: container)
        let text = storage.string as NSString
        var wraps: [Int] = []
        manager.enumerateLineFragments(forGlyphRange: NSRange(location: 0, length: manager.numberOfGlyphs)) { _, _, _, glyphs, _ in
            let start = manager.characterIndexForGlyph(at: glyphs.location)
            if start > 0 && text.character(at: start - 1) != 10 { wraps.append(start) }
        }
        guard wraps.count >= 3 else {
            fail("fixture: the commands wrap \(wraps.count) time(s) at 260pt, so the check would be vacuous", &ok)
            return
        }
        let space: unichar = 32
        let hyphen: unichar = 45
        for start in wraps {
            let before = text.character(at: start - 1)
            let first = text.character(at: start)
            check(first != space && (before == space || before == hyphen),
                  "the wrap at \(start) falls at a space or after a hyphen: "
                    + "\"\(text.substring(with: NSRange(location: max(0, start - 6), length: 6)))|"
                    + "\(text.substring(with: NSRange(location: start, length: min(6, text.length - start))))\"", &ok)
        }
    }
}

#endif
