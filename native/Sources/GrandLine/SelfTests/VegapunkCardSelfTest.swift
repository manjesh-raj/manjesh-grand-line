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
//  9. **Phase 4, the merge card**: the crewmate's risk statement read when a
//     snapshot carries one and "Not declared" everywhere when it does not
//     (GL-14), the seven readings' phrases and the risk line; the card on a
//     done task's In flight row and on no other row; no keys on a card that
//     merges; the merge gate (green, open, not a draft, no conflicts, a task
//     id); the pull request read and its story; and the answering setting
//     still off by default and still refusing answers, while a merge asks
//     only the lock.
// 10. **Phase 5, the preview**: `paths.preview` read only when a reading
//     carries one, and a value of any other shape read as unknown; none and
//     unknown reading differently, and neither ever read from disk, even
//     with a real file at the path (GL-14); a declared file refused outside
//     its task's folder (a link out, a sibling folder, `..`), as a web
//     address, a `file://` link or a relative path, as a folder, a FIFO, a
//     text file or an empty one, and offered in Finder over the cap; the
//     previews read for decision cards only and capped per reading; the
//     source reading them with the briefs; and the walls as words: the
//     content policy, the content rules, the one URL and the one navigation,
//     plus source guards on the web view's one load, its missing bridge and
//     the card's keys.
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
                     checkTheFooterFlows, checkCommandsWrapAtSpaces, checkTheRiskStatement, checkTheRiskWords,
                     checkTheMergeCardOnTheDesk, checkAMergeCardHasNoKeys, checkTheMergeGate,
                     checkThePullRequestRead, checkThePullRequestStory, checkAnsweringStaysOffBesideAMerge,
                     checkThePreviewPointer, checkUnknownIsNeverThere, checkThePreviewFileRules,
                     checkPreviewsAreForDecisions, checkTheSourceReadsPreviews, checkThePreviewWalls,
                     checkThePreviewSources] {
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
            check(call.actions.map(\.title) == ["Save and defer", "Abandon", "Critique", "Approve"]
                    && call.actions.map(\.role) == [.putAside, .abandon, .critique, .answer] && call.takesAnswer
                    && call.holdReason == reason && call.chats,
              "the study's buttons, ⌘4 to ⌘1, deferring with its own reason, and Chat: \(call.actions.map(\.title))",
                  &ok)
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
                    && widget.actions.map(\.role) == [.putAside, .abandon, .critique, .answer],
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
        check(call.actions.map(\.role) == [.abandon, .critique, .answer] && call.holdReason == nil
                && call.closing?.contains("cannot be deferred") == true,
              "it answers, and says why it cannot be deferred: \(String(describing: call.closing))", &ok)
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

    // MARK: 9 - Phase 4, the merge card

    static let mergeTask = "grandline-vegapunk-phase0"
    static let mergeURL = "https://github.com/example/grand-line/pull/662"
    private static let workingState = "\"current_state\": {\"state\": \"working\", \"source\": \"pane\", "
        + "\"detail\": \"harness busy (claude-hook)\""
    private static let prLine = "\"pr\": {\"url\": \"\(mergeURL)\", \"source\": \"meta\", \"head\": null},"

    /// A whole statement, in Infinitary's shape. Synthetic words: this
    /// repository is public.
    static let fullRisk = """
        {"declared": {
          "blast": {"level": "low", "why": "Only the lock screen's sign-in panel changes."},
          "behavior": {"level": "medium", "why": "Continue with Google appears beside the password."},
          "undo": {"level": "medium", "why": "A revert removes the button."},
          "evidence": {"level": "low", "why": "Signed in twice on the probe app."},
          "sensitivity": {"level": "high", "why": "It adds a sign-in."},
          "novelty": {"level": "MEDIUM", "why": "New sign-in code beside the existing lock screen."},
          "deps": {"level": "low", "why": "No new package."}
        }}
        """

    /// The real-shaped fixture with the in-flight task's crewmate done, so
    /// its pull request waits, and with `risk` on its task when given. Nil
    /// when an anchor drifted, so a check that uses it fails loudly instead
    /// of passing on the wrong fixture.
    static func mergeJSON(risk: String? = nil) -> String? {
        let json = VegapunkSnapshotSelfTest.fullJSON
        guard json.components(separatedBy: workingState).count == 2,
              json.components(separatedBy: prLine).count == 2 else { return nil }
        var out = json.replacingOccurrences(of: workingState, with: "\"current_state\": {\"state\": \"done\", "
            + "\"source\": \"status\", \"detail\": \"pull request open\"")
        if let risk { out = out.replacingOccurrences(of: prLine, with: prLine + "\n       \"risk\": \(risk),") }
        return out
    }

    static func decode(_ json: String) -> VegapunkFleetSnapshot? { VegapunkSnapshotSelfTest.decode(json) }

    private static func risk(_ json: String) -> VegapunkRisk? {
        try? JSONDecoder().decode(VegapunkRisk.self, from: Data(json.utf8))
    }

    private static func checkTheRiskStatement(_ ok: inout Bool) {
        print("\n-- the crewmate's risk statement, read only when the data carries one --")
        guard let full = risk(fullRisk) else {
            fail("a whole statement in Infinitary's shape did not decode", &ok)
            return
        }
        check(full.declaredCount == 7 && full.undeclared.isEmpty
                && full.reading(.sensitivity) == VegapunkRiskReading(level: .high, why: "It adds a sign-in.")
                && full.reading(.novelty)?.level == .medium,
              "all seven readings, a level in capitals included: \(full.declaredCount)", &ok)
        let partial = risk(#"{"declared": {"undo": {"level": "high"}, "blast": {"level": "low", "why": "  "},"#
            + #" "evidence": {"level": "severe", "why": "not a level"}, "deps": "low", "novelty": null}}"#)
        check(partial?.declaredCount == 2 && partial?.reading(.undo) == VegapunkRiskReading(level: .high, why: nil)
                && partial?.reading(.blast)?.why == nil && partial?.reading(.evidence) == nil
                && partial?.undeclared == [.behavior, .evidence, .sensitivity, .novelty, .deps],
              "a level it does not know, a bare word and a null are not declared, never low: "
                + "\(String(describing: partial?.undeclared))", &ok)
        for empty in [#"{}"#, #"{"declared": {}}"#, #"{"declared": null}"#, #"{"declared": "low"}"#,
                      #"{"declared": {"undo": {"level": "unknown"}}}"#] {
            check(risk(empty) == nil, "\(empty) declares nothing, so there is no statement", &ok)
        }
        let long = String(repeating: "word ", count: 40)
        let capped = risk(#"{"declared": {"blast": {"level": "low", "why": "\#(long)\n second line"}}}"#)
        let why = capped?.reading(.blast)?.why ?? ""
        check(why.count == VegapunkRisk.maximumWhyLength && why.hasSuffix("\u{2026}") && !why.contains("\n"),
              "a why is one line of at most \(VegapunkRisk.maximumWhyLength) characters: \(why.count)", &ok)

        // Through the snapshot: today's firstmate writes no risk key at all.
        guard let plain = mergeJSON().flatMap(decode), let declared = mergeJSON(risk: fullRisk).flatMap(decode),
              let odd = mergeJSON(risk: #""high""#).flatMap(decode) else {
            fail("fixture: the merge fixture's anchors drifted, or it did not decode", &ok)
            return
        }
        check(plain.task(id: mergeTask)?.risk == nil && plain.tasks.allSatisfy { $0.risk == nil },
              "the snapshot as firstmate writes it today carries no statement", &ok)
        check(declared.task(id: mergeTask)?.risk == full,
              "a task's risk key is read when the snapshot carries one", &ok)
        check(odd.task(id: mergeTask) != nil && odd.task(id: mergeTask)?.risk == nil,
              "a risk key of the wrong shape is not declared, and the task still reads", &ok)
    }

    private static func checkTheRiskWords(_ ok: inout Bool) {
        print("\n-- not declared reads as not declared, never as low (GL-14) --")
        check(VegapunkRiskWords.poseWord(nil) == "Not declared" && VegapunkRiskWords.wheelCaption(nil) == "Not declared"
                && VegapunkRiskWords.line(nil) == "Risk: Not declared",
              "no statement: the Log Pose, the wheel and the risk line all say Not declared", &ok)
        check(VegapunkRiskWords.poseWord(.init(level: .low, why: nil)) == "Easy to undo"
                && VegapunkRiskWords.poseWord(.init(level: .medium, why: nil)) == "Needs a step"
                && VegapunkRiskWords.poseWord(.init(level: .high, why: nil)) == "Hard to undo",
              "the Log Pose's three words", &ok)
        guard let full = risk(fullRisk) else {
            fail("the whole statement did not decode", &ok)
            return
        }
        check(VegapunkRiskWords.wheelCaption(full) == "Seven readings, by the crewmate",
              "the wheel's caption: \(VegapunkRiskWords.wheelCaption(full))", &ok)
        let line = VegapunkRiskWords.line(full)
        check(line == "Risk, by the crewmate: Sensitivity high \u{00B7} Behavior, Undo and Novelty medium "
                + "\u{00B7} the rest low",
              "the risk line names the high and the medium: \(line)", &ok)
        let some = VegapunkRisk(readings: [.undo: .init(level: .low, why: nil), .blast: .init(level: .low, why: nil)])
        let someLine = some.map(VegapunkRiskWords.line) ?? ""
        check(someLine == "Risk, by the crewmate: Blast radius and Undo low \u{00B7} Behavior, Evidence, "
                + "Sensitivity, Novelty and Dependencies not declared"
                && some.map(VegapunkRiskWords.wheelCaption) == "2 of 7 readings, by the crewmate",
              "a partial statement names what is low and what was not declared, never \"the rest low\": \(someLine)",
              &ok)
        let lows = Dictionary(VegapunkRiskDimension.allCases.map { ($0, VegapunkRiskReading(level: .low, why: nil)) },
                              uniquingKeysWith: { first, _ in first })
        check(VegapunkRisk(readings: lows).map(VegapunkRiskWords.line) == "Risk, by the crewmate: every reading low",
              "seven lows say so", &ok)
        check(VegapunkRisk(readings: [:]) == nil, "a statement with nothing in it is not made", &ok)
        let note = VegapunkRiskWords.note(.undo, full.reading(.undo))
        check(note.head == "Undo \u{00B7} needs a step: saved data or settings moved"
                && note.body == "A revert removes the button."
                && VegapunkRiskWords.note(.deps, nil).head == "Dependencies \u{00B7} not declared",
              "a note is Infinitary's \"{dimension} \u{00B7} {phrase}\", then the crewmate's why: \(note.head)", &ok)
        check(VegapunkRiskDimension.allCases.map(\.name) == ["Blast radius", "Behavior", "Undo", "Evidence",
                                                             "Sensitivity", "Novelty", "Dependencies"],
              "the seven, clockwise from the top", &ok)
        for dimension in VegapunkRiskDimension.allCases {
            let phrases = VegapunkRiskLevel.allCases.map(dimension.phrase)
            check(Set(phrases).count == 3 && phrases.allSatisfy { !$0.isEmpty },
                  "\(dimension.name) has three distinct phrases: \(phrases)", &ok)
        }
        check(VegapunkRiskWords.joined(["A"]) == "A" && VegapunkRiskWords.joined(["A", "B"]) == "A and B"
                && VegapunkRiskWords.joined(["A", "B", "C"]) == "A, B and C" && VegapunkRiskWords.joined([]).isEmpty,
              "lists read the same on every Mac", &ok)
    }

    private static func checkTheMergeCardOnTheDesk(_ ok: inout Bool) {
        print("\n-- a merge card on a done task's In flight row, and on no other --")
        guard let snapshot = mergeJSON().flatMap(decode), let working = VegapunkSnapshotSelfTest.fullSnapshot() else {
            fail("fixture: the merge fixture did not decode", &ok)
            return
        }
        let id = "flight:\(mergeTask)"
        check(card(makeDesk(working), id) == nil && working.task(id: mergeTask)?.prURL == mergeURL,
              "fixture: with its crewmate still working, the same task keeps the read-only detail", &ok)
        let desk = makeDesk(snapshot)
        guard let merge = card(desk, id) else {
            fail("the done task with a pull request has no card", &ok)
            return
        }
        check(merge.kind == .decision && merge.author == .crewmate && merge.authorWords == "claude"
                && merge.taskID == mergeTask && merge.headline == "Vegapunk phase 0, the desk",
              "a decision from the crewmate, about its own task: \(merge.stampDetail)", &ok)
        check(merge.merge == VegapunkCardMerge(url: mergeURL, risk: nil, repo: "grand-line") && merge.merges
                && merge.actions.map(\.role) == [.readChecks, .merge] && !merge.takesAnswer && merge.questions.isEmpty,
              "it merges this task's pull request, reads its checks again, and takes no answer: "
                + "\(merge.actions.map(\.title))", &ok)
        check(desk.row(id: id)?.lead == "Pull request to merge" && desk.row(id: id)?.leadTone == .info,
              "its row says a pull request waits: \(String(describing: desk.row(id: id)?.lead))", &ok)
        check(VegapunkDeskModel.cardTaskIDs(in: snapshot).contains(mergeTask),
              "its brief is read, so You asked can show", &ok)
        check(desk.sections.first { $0.id == .waiting }?.rows.contains { $0.taskID == mergeTask } == false,
              "it stays In flight: Waiting on you still counts calls", &ok)
        guard let declared = mergeJSON(risk: fullRisk).flatMap(decode) else {
            fail("fixture: the merge fixture with a statement did not decode", &ok)
            return
        }
        check(card(makeDesk(declared), id)?.merge?.risk == risk(fullRisk),
              "a declared statement rides on the card", &ok)
        check(card(makeDesk(declared), id)?.questionDigest != merge.questionDigest
                || card(makeDesk(declared), id)?.merge?.url == merge.merge?.url,
              "the digest follows the pull request it asks about", &ok)

        var asked = snapshot
        var held = snapshot
        var bare = snapshot
        var parked = snapshot
        guard let task = snapshot.tasks.firstIndex(where: { $0.id == mergeTask }),
              let record = snapshot.backlog.records.firstIndex(where: { $0.id == mergeTask }) else {
            fail("fixture: the task or its record is missing", &ok)
            return
        }
        asked.tasks[task].openDecisions = [.init(key: "copy", verb: "ask", summary: "Which words?")]
        bare.tasks[task].prURL = nil
        parked.tasks[task].currentState?.state = "parked"
        held.backlog.records[record].holdBucketRaw = "live"
        held.backlog.records[record].holdKind = "captain"
        held.backlog.records[record].holdReason = "Wait for the lock screen"
        check(card(makeDesk(asked), id) == nil, "a question still open keeps it from merging", &ok)
        check(card(makeDesk(bare), id) == nil, "no pull request, no merge card", &ok)
        check(card(makeDesk(parked), id) == nil, "a crewmate that is not done brings no merge", &ok)
        check(held.backlog.records[record].isCaptainHold
                && makeDesk(held).rows.compactMap(\.card).allSatisfy { !$0.merges },
              "a captain hold keeps its hold card, never a merge: the script refuses a held row", &ok)
        // The row picks a hold's own card before it asks for a merge, so ask
        // the rule itself too: it holds whatever order a row is built in.
        check(VegapunkDeskModel.mergeURL(snapshot.backlog.records[record], task: snapshot.tasks[task]) != nil,
              "fixture: the same row, not held, has a pull request to merge", &ok)
        check(VegapunkDeskModel.mergeURL(held.backlog.records[record], task: held.tasks[task]) == nil,
              "a held row has no pull request to merge, whichever card a row asks for first", &ok)
    }

    private static func checkAMergeCardHasNoKeys(_ ok: inout Bool) {
        print("\n-- a card that merges has no keys at all --")
        guard let merge = mergeJSON().flatMap(decode).flatMap({ card(makeDesk($0), "flight:\(mergeTask)") }) else {
            fail("fixture: no merge card", &ok)
            return
        }
        check(merge.actions.indices.allSatisfy { merge.key(ofActionAt: $0) == nil },
              "neither button has a key, the default included", &ok)
        check((0...9).allSatisfy { merge.actionIndex(forKey: $0) == nil },
              "no digit presses anything, so no habit can merge", &ok)
        let other = sample(actions: [.init(role: .readChecks, title: "Read"), .init(role: .readAgain, title: "Again")])
        check(other.key(ofActionAt: 1) == 1 && !other.merges,
              "fixture: the same two-button shape without a merge keeps ⌘1", &ok)
    }

    static func pr(checks: String = "green", state: String = "OPEN", draft: Bool = false,
                   mergeable: String? = "MERGEABLE") -> VegapunkPullRequest {
        VegapunkPullRequest(url: mergeURL, number: 662, title: "Vegapunk phase 0", state: state, isDraft: draft,
                            additions: 1204, deletions: 38, reviewDecision: "APPROVED", mergeable: mergeable,
                            checks: checks, failingChecks: checks == "red" ? ["build", "lint"] : [],
                            story: VegapunkStory())
    }

    private static func checkTheMergeGate(_ ok: inout Bool) {
        print("\n-- the merge gate: green, open, ready, no conflicts, a task id --")
        func gate(_ reading: VegapunkPullRequestReading, task: String = mergeTask) -> VegapunkMergeGate.State {
            VegapunkMergeGate.state(reading, taskID: task)
        }
        let at = readAt
        check(gate(.read(pr(), at: at)) == .ready && VegapunkMergeGate.words(.ready) == nil,
              "green checks on an open pull request: ready, and nothing said against it", &ok)
        let cases: [(VegapunkPullRequestReading, String, VegapunkMergeGate.State)] = [
            (.notRead, "not read yet", .reading),
            (.reading, "being read", .reading),
            (.failed("gh said: no", at: at), "a read that failed", .notRead("gh said: no")),
            (.unsupported("not GitHub"), "a forge it does not read", .notRead("not GitHub")),
            (.read(pr(checks: "red"), at: at), "red checks", .checks("red")),
            (.read(pr(checks: "pending"), at: at), "pending checks", .checks("pending")),
            (.read(pr(checks: "none"), at: at), "no checks", .checks("none")),
            (.read(pr(checks: "GREEN"), at: at), "a word that is not the app's green", .checks("GREEN")),
            (.read(pr(draft: true), at: at), "a draft", .draft),
            (.read(pr(mergeable: "CONFLICTING"), at: at), "conflicts", .conflicts),
            (.read(pr(state: "MERGED"), at: at), "already merged", .notOpen("MERGED")),
            (.read(pr(state: "CLOSED"), at: at), "closed", .notOpen("CLOSED")),
        ]
        for (reading, name, expected) in cases {
            let state = gate(reading)
            check(state == expected && VegapunkMergeGate.words(state)?.isEmpty == false,
                  "\(name): \(state), and the card says why: \(VegapunkMergeGate.words(state) ?? "nothing")", &ok)
        }
        check(VegapunkMergeGate.words(.notRead("gh said: HTTP 502: Bad Gateway (https://api.github.com/graphql)"))
                == "gh said: HTTP 502: Bad Gateway (https://api.github.com/graphql). Merging from here waits until "
                    + "the checks can be read."
                && VegapunkMergeGate.words(.notRead("gh could not start.")) == "gh could not start. Merging from here "
                    + "waits until the checks can be read.",
              "gh's words end their sentence before the card's own, with no stop doubled", &ok)
        check(gate(.read(pr(mergeable: "UNKNOWN"), at: at)) == .ready,
              "GitHub still computing mergeability does not block: the script reads it again", &ok)
        for bad in ["-rf", "has space", ""] {
            check(gate(.read(pr(), at: at), task: bad) == .noTask, "\"\(bad)\" is no task a merge can name", &ok)
        }
        check(VegapunkMergeGate.words(.checks("red"))?.contains("failing") == true
                && VegapunkMergeGate.failingWords(["build", "lint"]) == "Failing: build and lint"
                && VegapunkMergeGate.failingWords(["a", "b", "c", "d", "e"]) == "Failing: a, b, c and 2 more"
                && VegapunkMergeGate.failingWords([]) == nil,
              "red checks are named", &ok)
        check(VegapunkMergeGate.lineCount(pr()) == "+1,204 \u{2212}38" && VegapunkMergeGate.lineCount(nil) == nil,
              "the line count is the forge's, with no zero for a count not read: "
                + "\(VegapunkMergeGate.lineCount(pr()) ?? "none")", &ok)
        let unread = VegapunkPullRequest(url: mergeURL, number: nil, title: "", state: "OPEN", isDraft: false,
                                         additions: nil, deletions: 3, reviewDecision: nil, mergeable: nil,
                                         checks: "green", failingChecks: [], story: VegapunkStory())
        check(VegapunkMergeGate.lineCount(unread) == nil && VegapunkMergeGate.reviewPill(unread) == nil,
              "half a count is no count, and no review decision is no pill", &ok)
        check(VegapunkMergeGate.checksPill(.read(pr(), at: at)).words == "Checks passed"
                && VegapunkMergeGate.checksPill(.read(pr(checks: "red"), at: at)).tone == .alarm
                && VegapunkMergeGate.checksPill(.reading).words == "Reading checks\u{2026}"
                && VegapunkMergeGate.checksPill(.failed("x", at: at)).words == "Checks not read",
              "the checks pill's words and tones", &ok)
        check(VegapunkMergeGate.grouped(0) == "0" && VegapunkMergeGate.grouped(999) == "999"
                && VegapunkMergeGate.grouped(1000) == "1,000" && VegapunkMergeGate.grouped(1234567) == "1,234,567",
              "thousands grouped the same on every Mac", &ok)
    }

    private static func checkThePullRequestRead(_ ok: inout Bool) {
        print("\n-- one pull request, read from GitHub --")
        let good = ["https://github.com/example/grand-line/pull/662", "https://github.com/a-b/c.d_e/pull/1/",
                    "https://enterprise.github.com/org/repo/pull/12"]
        let bad = ["http://github.com/a/b/pull/1", "https://github.com/a/b/issues/1", "-https://github.com/a/b/pull/1",
                   "https://github.com.evil.example/a/b/pull/1", "https://gitlab.com/a/b/-/merge_requests/1",
                   "file:///tmp/pull/1", "https://github.com/a/b/pull/1?x=1", "https://github.com/a/b/pull/1 --admin",
                   "https://bitbucket.org/a/b/pull-requests/1", ""]
        for url in good {
            check(VegapunkPullRequestReader.isGitHubPullRequest(url) && VegapunkPullRequestReader.unsupportedReason(url) == nil,
                  "read: \(url)", &ok)
        }
        for url in bad {
            check(!VegapunkPullRequestReader.isGitHubPullRequest(url)
                    && VegapunkPullRequestReader.unsupportedReason(url) != nil,
                  "not read, and never passed on: \(url)", &ok)
        }
        check(VegapunkPullRequestReader.number(in: mergeURL) == 662
                && VegapunkPullRequestReader.number(in: "https://github.com/a/b/pull/7/") == 7
                && VegapunkPullRequestReader.repoName(in: mergeURL) == "grand-line"
                && VegapunkPullRequestReader.repoName(in: "https://gitlab.com/a/b") == nil,
              "the number and the repository, from the URL", &ok)
        check(VegapunkPullRequestReader.arguments(url: mergeURL) == ["pr", "view", mergeURL, "--json",
                                                                     VegapunkPullRequestReader.fields]
                && VegapunkPullRequestReader.fields.contains("statusCheckRollup")
                && VegapunkPullRequestReader.fields.contains("isDraft"),
              "gh pr view <url> --json, with the rollup the checks come from", &ok)
        let reply = """
            {"number": 662, "title": "Vegapunk phase 0", "url": "\(mergeURL)", "state": "OPEN", "isDraft": false,
             "additions": 1204, "deletions": 38, "reviewDecision": "", "mergeable": "MERGEABLE",
             "statusCheckRollup": [{"name": "build", "conclusion": "SUCCESS", "status": "COMPLETED"},
                                   {"name": "lint", "conclusion": "FAILURE", "status": "COMPLETED"},
                                   {"context": "ci/legacy", "state": "ERROR"}],
             "body": "## Summary\\nThe desk.\\n\\n## Reason\\nThe captain asked for it."}
            """
        guard let read = VegapunkPullRequestReader.parse(Data(reply.utf8), url: mergeURL) else {
            fail("a pull request in gh's shape did not parse", &ok)
            return
        }
        check(read.number == 662 && read.isOpen && !read.isDraft && read.additions == 1204 && read.deletions == 38
                && read.reviewDecision == nil && read.mergeable == "MERGEABLE",
              "the pull request's own fields, and an empty review decision read as none", &ok)
        check(read.story.whatChanged == "The desk." && read.story.why == "The captain asked for it.",
              "its description's Summary and Reason are the story: \(read.story)", &ok)
        check(read.checks == "red" && read.failingChecks == ["lint", "ci/legacy"],
              "the checks through the app's one reading of a rollup, failures by name: \(read.failingChecks)", &ok)
        check(read.checks == OpenPRsSource.mapGithubChecks(
                [["conclusion": "SUCCESS"], ["conclusion": "FAILURE"], ["state": "ERROR"]]),
              "the same word the Review page would read", &ok)
        let green = reply.replacingOccurrences(of: "\"FAILURE\"", with: "\"SUCCESS\"")
            .replacingOccurrences(of: "\"ERROR\"", with: "\"SUCCESS\"")
        check(VegapunkPullRequestReader.parse(Data(green.utf8), url: mergeURL)?.checks == "green",
              "fixture: the same reply with every check passing reads green", &ok)
        let pending = reply.replacingOccurrences(of: "\"FAILURE\", \"status\": \"COMPLETED\"",
                                                 with: "\"\", \"status\": \"IN_PROGRESS\"")
            .replacingOccurrences(of: "\"ERROR\"", with: "\"PENDING\"")
        check(VegapunkPullRequestReader.parse(Data(pending.utf8), url: mergeURL)?.checks == "pending",
              "a check still running reads pending", &ok)
        for junk in ["", "[]", "{}", "{\"state\": 3}", "not json", "{\"state\": \"\"}"] {
            check(VegapunkPullRequestReader.parse(Data(junk.utf8), url: mergeURL) == nil,
                  "\(junk.isEmpty ? "nothing" : junk) is not a pull request", &ok)
        }
        let huge = Data(repeating: 32, count: VegapunkPullRequestReader.maximumReplyBytes + 1)
        check(VegapunkPullRequestReader.parse(huge, url: mergeURL) == nil, "a reply past the cap is not read (GL-35)",
              &ok)
        let at = readAt
        let readOK = VegapunkActions.pullRequestReading(of: VegapunkSnapshotSelfTest.exited(reply), url: mergeURL, at: at)
        let refused = VegapunkActions.pullRequestReading(
            of: VegapunkSnapshotSelfTest.exited("", stderr: "no pull requests found", status: 1), url: mergeURL, at: at)
        let timedOut = VegapunkActions.pullRequestReading(
            of: SubprocessResult(outcome: .timedOut, status: -1, stdoutData: Data(), stderrData: Data(), duration: 30),
            url: mergeURL, at: at)
        check(readOK.pullRequest?.number == 662 && refused == .failed("gh said: no pull requests found", at: at)
                && timedOut.pullRequest == nil && VegapunkMergeGate.state(timedOut, taskID: mergeTask) != .ready,
              "a read that failed or ran out of time is never green", &ok)
    }

    private static func checkThePullRequestStory(_ ok: inout Bool) {
        print("\n-- the story, from the pull request's own headings --")
        let body = """
            <!-- a template comment -->
            ## Summary
            - The merge card, the **Log Pose** and the wheel.
            - See [the study](https://example.com/study) for the shapes.

            ![a picture](https://example.com/a.png)
            ## Reason
            The captain asked for `Phase 4`.
            ```
            ## Not a heading in a code block
            ```
            ### How it was tested
            Three suites.
            ## Not verified:
            The live merge, which is the captain's own check.
            ## Something else
            Ignored.
            """
        let story = VegapunkStoryReader.story(fromBody: body)
        check(story.whatChanged == "\u{2022} The merge card, the Log Pose and the wheel.\n\u{2022} See the study for the "
                + "shapes.",
              "Summary is What changed, with bullets, links as their words and no picture: "
                + "\(story.whatChanged ?? "none")", &ok)
        check(story.why == "The captain asked for Phase 4.\n\n## Not a heading in a code block",
              "Reason is Why, and a heading inside a code block stays text: \(story.why ?? "none")", &ok)
        check(story.howChecked == "Three suites." && story.notDone == "The live merge, which is the captain\u{2019}s own "
                .replacingOccurrences(of: "\u{2019}", with: "'") + "check.",
              "How it was tested and Not verified fill the two folds: \(story.howChecked ?? "none")", &ok)
        check(VegapunkStoryReader.story(fromBody: "Just words, no headings.").isEmpty
                && VegapunkStoryReader.story(fromBody: "").isEmpty
                && VegapunkStoryReader.story(fromBody: "## Why\n\n<!-- empty -->\n").isEmpty,
              "a description with no heading this reads, or an empty one, tells no story", &ok)
        let long = "## Why\n" + (1...40).map { "Line \($0) of a long reason." }.joined(separator: "\n")
        let capped = VegapunkStoryReader.story(fromBody: long).why ?? ""
        check(capped.components(separatedBy: "\n").count == VegapunkStoryReader.maximumSectionLines
                && capped.count <= VegapunkStoryReader.maximumSectionLength,
              "a long section is capped (GL-35): \(capped.components(separatedBy: "\n").count) lines", &ok)
        check(VegapunkStoryReader.matches("summary of changes", VegapunkStoryReader.whatChangedHeadings)
                && !VegapunkStoryReader.matches("summarywise", VegapunkStoryReader.whatChangedHeadings)
                && VegapunkStoryReader.matches("what\u{2019}s changed", VegapunkStoryReader.whatChangedHeadings),
              "a heading matches by its words, not by a prefix of a word", &ok)
    }

    private static func checkAnsweringStaysOffBesideAMerge(_ ok: inout Bool) {
        print("\n-- answering stays off by default, and a merge asks only the lock --")
        let wasLocked = AppLockGate.shared.isLocked
        let wasOn = AppSettings.shared.vegapunkAnswersCalls
        defer {
            AppLockGate.shared.setLocked(wasLocked)
            AppSettings.shared.vegapunkAnswersCalls = wasOn
        }
        // A fresh preference domain, as a new Mac has (AppDefaults).
        check(!AppSettings.shared.vegapunkAnswersCalls, "answering calls still starts off", &ok)
        AppLockGate.shared.setLocked(false)
        check(VegapunkActions.gateRefusal() == .answeringOff,
              "unlocked and off, an answer is still refused as off", &ok)
        check(VegapunkActions.mergeGateRefusal() == nil,
              "the answering setting does not gate a merge: the Merge button and its checks do", &ok)
        AppLockGate.shared.setLocked(true)
        check(VegapunkActions.mergeGateRefusal() == .mergeLocked
                && VegapunkActions.Refusal.mergeLocked.message.contains("Unlock"),
              "locked, nothing merges: \(VegapunkActions.Refusal.mergeLocked.message)", &ok)
        AppSettings.shared.vegapunkAnswersCalls = true
        check(VegapunkActions.mergeGateRefusal() == .mergeLocked, "turning answering on does not open a locked app",
              &ok)
    }

    // MARK: 10 - Phase 5, the preview

    /// `json` with `pointer` as `paths.preview` on `task`'s entry. A task the
    /// fixture has no entry for (a captain's hold) gets a small one, as a
    /// reading would carry for a hold whose crewmate wrote a preview. Nil
    /// when an anchor drifted.
    static func previewJSON(_ json: String = VegapunkSnapshotSelfTest.fullJSON, task: String,
                            pointer: String) -> String? {
        let report = "\"report\": {\"path\": \"/tmp/fm-fixture-home/data/\(task)/report.md\", \"present\": "
        if let found = json.range(of: report) {
            guard let close = json.range(of: "}}", range: found.upperBound..<json.endIndex) else { return nil }
            return json.replacingCharacters(in: close, with: "}, \"preview\": \(pointer)}")
        }
        let anchor = "\"tasks\": [\n"
        guard json.components(separatedBy: anchor).count == 2 else { return nil }
        var entry = "  {\"id\": \"\(task)\", \"kind\": \"captain\", \"harness\": \"claude\", "
        entry += "\"project\": \"grand-line\", \"paths\": {\"preview\": \(pointer)}, "
        entry += "\"current_state\": {\"state\": \"working\", \"source\": \"status-log\", "
        entry += "\"detail\": \"waiting on the captain\"}, \"backlog\": {\"id\": \"\(task)\", \"state\": \"queued\"}},\n"
        return json.replacingOccurrences(of: anchor, with: anchor + entry)
    }

    /// A pointer naming `path`, `present` as the JSON says it.
    static func previewPointer(_ path: String, present: String = "true") -> String {
        "{\"path\": \"\(path)\", \"present\": \(present)}"
    }

    /// Writes `data` at `path` under `home`, folders and all.
    @discardableResult
    static func put(_ home: URL, _ path: String, _ data: Data) -> URL {
        let url = home.appendingPathComponent(path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url)
        return url
    }

    private static func isReady(_ state: VegapunkPreviewState) -> Bool {
        if case .ready = state { return true }
        return false
    }

    private static func checkThePreviewPointer(_ ok: inout Bool) {
        print("\n-- the preview pointer: read only when the reading carries one --")
        let task = "grandline-lock-fix"
        let path = "/tmp/fm-fixture-home/data/\(task)/preview.html"
        let table: [(String, VegapunkPreviewPointer?)] = [
            ("null", nil),
            (previewPointer(path), VegapunkPreviewPointer(path: path, present: true)),
            (previewPointer(path, present: "false"), VegapunkPreviewPointer(path: path, present: false)),
            (previewPointer(path, present: "null"), VegapunkPreviewPointer(path: path, present: nil)),
            (previewPointer(path, present: "\"yes\""), VegapunkPreviewPointer(path: path, present: nil)),
            (previewPointer(path, present: "1"), VegapunkPreviewPointer(path: path, present: nil)),
            ("{\"path\": \"\(path)\"}", VegapunkPreviewPointer(path: path, present: nil)),
            ("\"\(path)\"", VegapunkPreviewPointer(path: nil, present: nil)),
            ("[\"\(path)\"]", VegapunkPreviewPointer(path: nil, present: nil)),
        ]
        guard let bare = decode(VegapunkSnapshotSelfTest.fullJSON) else {
            return fail("fixture: the full fixture did not decode", &ok)
        }
        check(bare.tasks.count >= 3, "fixture: the reading has tasks to carry a pointer: \(bare.tasks.count)", &ok)
        check(bare.tasks.allSatisfy { $0.preview == nil },
              "today's reading carries no preview key, so no task has a pointer", &ok)
        for (raw, expected) in table {
            guard let json = previewJSON(task: task, pointer: raw), let snapshot = decode(json) else {
                fail("fixture: a pointer of \(raw) did not make a readable reading", &ok)
                continue
            }
            let read = snapshot.task(id: task)?.preview
            check(read == expected, "paths.preview of \(raw) reads as \(String(describing: expected)): "
                  + "\(String(describing: read))", &ok)
            check(snapshot.tasks.count == bare.tasks.count, "and the reading's other tasks are read as before", &ok)
            check(snapshot.task(id: task)?.reportPath == bare.task(id: task)?.reportPath,
                  "and the task's report pointer is read as before", &ok)
        }
    }

    private static func checkUnknownIsNeverThere(_ ok: inout Bool) {
        print("\n-- none and unknown read differently, and neither is read from disk (GL-14) --")
        let home = VegapunkSnapshotSelfTest.makeHome(script: nil)
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let file = put(home, "data/t1/preview.html", Data("<p>a real page</p>".utf8))
        // Discriminating power: the very same path, said to be there, is read.
        let there = VegapunkPreview.state(for: .init(path: file.path, present: true), taskID: "t1", home: home)
        check(isReady(there), "fixture: the file at the path is read when the reading says it is there: \(there)", &ok)
        let table: [(VegapunkPreviewPointer?, VegapunkPreviewState)] = [
            (nil, .none),
            (VegapunkPreviewPointer(path: file.path, present: false), .none),
            (VegapunkPreviewPointer(path: file.path, present: nil), .unknown),
            (VegapunkPreviewPointer(path: nil, present: nil), .unknown),
        ]
        for (pointer, expected) in table {
            let state = VegapunkPreview.state(for: pointer, taskID: "t1", home: home)
            check(state == expected, "\(String(describing: pointer)) is \(expected), with a real file at its path: "
                  + "\(state)", &ok)
        }
        check(VegapunkPreview.words(for: .none) == "No preview declared",
              "none reads \"No preview declared\": \(VegapunkPreview.words(for: .none) ?? "nil")", &ok)
        let unknownWords = VegapunkPreview.words(for: .unknown) ?? ""
        check(!unknownWords.isEmpty && unknownWords != VegapunkPreview.words(for: .none),
              "GL-14: unknown reads differently from none: \(unknownWords)", &ok)
        check(VegapunkPreview.words(for: there) == nil, "a ready preview has no line: it has a page", &ok)
        // A reading that did not come through the source read no file.
        check(VegapunkPreview.unread(.init(path: file.path, present: true))
                == .unreadable(VegapunkPreview.Reason.notRead),
              "a declared file not read with this reading is neither there nor none", &ok)
        check(VegapunkPreview.unread(.init(path: file.path, present: nil)) == .unknown,
              "and an unknown one stays unknown", &ok)
        check(VegapunkPreview.unread(nil) == .none, "and no pointer is none", &ok)
    }

    private static func checkThePreviewFileRules(_ ok: inout Bool) {
        print("\n-- a declared preview: an HTML file inside its task's folder, capped, or refused with a reason --")
        let home = VegapunkSnapshotSelfTest.makeHome(script: nil)
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let page = Data("<!doctype html><p>four worlds</p>".utf8)
        let good = put(home, "data/t1/preview.html", page)
        let other = put(home, "data/t2/preview.html", page)
        let sibling = put(home, "data/t1-b/preview.html", page)
        let outside = put(home, "outside/secret.html", Data("<p>not the task's</p>".utf8))
        let upper = put(home, "data/t1/PAGE.HTM", page)
        let text = put(home, "data/t1/notes.txt", page)
        let empty = put(home, "data/t1/empty.html", Data())
        let exact = put(home, "data/t1/exact.html", Data(repeating: 0x78, count: VegapunkPreview.byteCap))
        let marked = put(home, "data/t1/marked.html", Data([0xEF, 0xBB, 0xBF]) + page)
        let wide = put(home, "data/t1/wide.html", Data([0xFF, 0xFE, 0x3C, 0x00, 0x70, 0x00, 0x3E, 0x00]))
        let broken = put(home, "data/t1/broken.html", page + Data([0xC3, 0x28]))
        let shadow = put(home, "data/t1/shadow.html",
                         Data("<x-a><template ShadowRootMode=\"closed\"><a href=\"#\">in</a></template></x-a>".utf8))
        let over = put(home, "data/t1/over.html", Data(repeating: 0x78, count: VegapunkPreview.byteCap + 1))
        let locked = put(home, "data/t1/locked.html", page)
        let manager = FileManager.default
        let folder = home.appendingPathComponent("data/t1/folder.html")
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let pipe = home.appendingPathComponent("data/t1/pipe.html")
        let piped = mkfifo(pipe.path, 0o600) == 0
        let linkIn = home.appendingPathComponent("data/t1/inner.html")
        let linkOut = home.appendingPathComponent("data/t1/link.html")
        let linkUp = home.appendingPathComponent("data/t1/up.html")
        try? manager.createSymbolicLink(atPath: linkIn.path, withDestinationPath: good.path)
        try? manager.createSymbolicLink(atPath: linkOut.path, withDestinationPath: other.path)
        try? manager.createSymbolicLink(atPath: linkUp.path, withDestinationPath: "../../outside/secret.html")
        try? manager.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked.path) }
        check(piped, "fixture: a FIFO named like a preview", &ok)
        check(manager.fileExists(atPath: VegapunkPreview.resolved(linkUp.path) ?? "/nonexistent"),
              "fixture: the relative link really reaches a readable file outside the folder", &ok)

        func state(_ path: String, task: String = "t1") -> VegapunkPreviewState {
            VegapunkPreview.state(for: VegapunkPreviewPointer(path: path, present: true), taskID: task, home: home)
        }
        let realGood = URL(fileURLWithPath: VegapunkPreview.resolved(good.path) ?? good.path)
        check(state(good.path) == .ready(VegapunkPreviewDocument(data: page, url: realGood)),
              "a page in its task's own folder is read, bytes and all: \(state(good.path))", &ok)
        check(state(linkIn.path) == .ready(VegapunkPreviewDocument(data: page, url: realGood)),
              "a link that stays inside the folder is followed to the file it names", &ok)
        check(isReady(state(upper.path)), "an .HTM in capitals is HTML too", &ok)
        check(isReady(state(marked.path)), "UTF-8 with its byte order mark is read: \(state(marked.path))", &ok)
        let exactState = state(exact.path)
        if case .ready(let document) = exactState {
            check(document.data.count == VegapunkPreview.byteCap, "a page of exactly the cap is read whole", &ok)
        } else {
            fail("a page of exactly the cap is refused: \(exactState)", &ok)
        }
        let realOver = URL(fileURLWithPath: VegapunkPreview.resolved(over.path) ?? over.path)
        check(state(over.path) == .tooLarge(bytes: VegapunkPreview.byteCap + 1, url: realOver),
              "one byte over the cap is offered in Finder, never read: \(state(over.path))", &ok)
        let overWords = VegapunkPreview.words(for: state(over.path)) ?? ""
        check(overWords.contains("513 KB") && overWords.contains("512 KB"),
              "and the line says by how much, rounded up so it never reads as the cap: \(overWords)", &ok)

        typealias Reason = VegapunkPreview.Reason
        let refusals: [(String, String, VegapunkPreviewState)] = [
            ("another task's folder", other.path, .refused(Reason.outside)),
            ("a sibling folder whose name starts the same", sibling.path, .refused(Reason.outside)),
            ("a file outside every task", outside.path, .refused(Reason.outside)),
            ("a link out to another task", linkOut.path, .refused(Reason.outside)),
            ("a relative link up and out", linkUp.path, .refused(Reason.outside)),
            ("a path that climbs out with ..", home.path + "/data/t1/../../outside/secret.html",
             .refused(Reason.outside)),
            ("a web address", "http://127.0.0.1:9/preview.html", .refused(Reason.notAPath)),
            ("a file:// link", "file://" + good.path, .refused(Reason.notAPath)),
            ("a relative path", "data/t1/preview.html", .refused(Reason.notAPath)),
            ("a home-relative path", "~/preview.html", .refused(Reason.notAPath)),
            ("a path with a NUL", good.path + "\u{0}.txt", .refused(Reason.notAPath)),
            ("an empty path", "  ", .refused(Reason.noPath)),
            ("a text file", text.path, .refused(Reason.notHTML)),
            ("a folder", folder.path, .refused(Reason.notAFile)),
            ("a FIFO, without blocking", pipe.path, .refused(Reason.notAFile)),
            ("an empty file", empty.path, .refused(Reason.empty)),
            ("UTF-16 with its byte order mark", wide.path, .refused(Reason.notUTF8)),
            ("bytes that are not UTF-8", broken.path, .refused(Reason.notUTF8)),
            ("a shadow root declared in the markup, in any case", shadow.path, .refused(Reason.shadowRoot)),
            ("a file that is not there", home.path + "/data/t1/gone.html", .unreadable(Reason.missing)),
        ]
        for (what, path, expected) in refusals {
            let got = state(path)
            check(got == expected, "\(what): \(expected), got \(got)", &ok)
        }
        check(state(good.path, task: "../t1") == .refused(Reason.badTask), "a task id that is not a slug", &ok)
        check(state(good.path, task: "t9") == .unreadable(Reason.noFolder), "a task with no data folder", &ok)
        if case .unreadable(let why) = state(locked.path) {
            check(why == String(cString: strerror(EACCES)), "a file it may not read says why: \(why)", &ok)
        } else {
            fail("a file it may not read is not unreadable: \(state(locked.path))", &ok)
        }
        let outsideWords = VegapunkPreview.words(for: .refused(Reason.outside)) ?? ""
        check(outsideWords.hasPrefix("Not shown: "), "a refusal is said as one: \(outsideWords)", &ok)
    }

    private static func checkPreviewsAreForDecisions(_ ok: inout Bool) {
        print("\n-- a preview is read for a decision's card only, and at most \(VegapunkPreview.maximumPreviews) a reading --")
        guard let snapshot = decode(VegapunkSnapshotSelfTest.fullJSON) else {
            return fail("fixture: the full fixture did not decode", &ok)
        }
        let ids = VegapunkDeskModel.previewTaskIDs(in: snapshot)
        check(ids.contains("grandline-palette-call") && ids.contains("grandline-lock-fix"),
              "a hold's and a question's tasks are read: \(ids)", &ok)
        check(!ids.contains("grandline-unknown-lane") && !ids.contains("grandline-whiteboard-sync")
                && !ids.contains("grandline-energy-scout"),
              "an attention's, a landing's and a scout's are not: \(ids)", &ok)
        // Today's reading: every decision says "No preview declared", and
        // every other card draws no Preview section at all.
        let desk = makeDesk(snapshot)
        var decisions = 0
        var others = 0
        for row in desk.rows {
            guard let card = row.card else { continue }
            if card.kind == .decision {
                decisions += 1
                check(card.preview == VegapunkPreviewState.none, "\(row.id), a decision, says none: "
                      + "\(String(describing: card.preview))", &ok)
            } else {
                others += 1
                check(card.preview == nil, "\(row.id), a \(card.kind), has no Preview section", &ok)
            }
        }
        check(decisions >= 3 && others >= 2, "fixture: \(decisions) decisions and \(others) other cards", &ok)

        // A pointer on an attention's task is never read.
        let home = VegapunkSnapshotSelfTest.makeHome(script: nil)
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let page = Data("<p>never read</p>".utf8)
        let looked = put(home, "data/grandline-unknown-lane/preview.html", page)
        if let json = previewJSON(task: "grandline-unknown-lane", pointer: previewPointer(looked.path)),
           let read = decode(json) {
            let states = VegapunkPreview.states(home: home, snapshot: read)
            check(states["grandline-unknown-lane"] == nil, "an attention's preview is not read: \(states)", &ok)
            check(read.task(id: "grandline-unknown-lane")?.preview?.present == true,
                  "fixture: the attention's task does carry a pointer", &ok)
        } else {
            fail("fixture: the attention's pointer did not make a reading", &ok)
        }

        // The cap: one task past it is not read, and says why.
        var tasks: [String] = []
        let count = VegapunkPreview.maximumPreviews + 1
        for index in 0..<count {
            let id = "many-\(index)"
            let file = put(home, "data/\(id)/preview.html", page)
            var task = "{\"id\": \"\(id)\", \"paths\": {\"preview\": \(previewPointer(file.path))}, "
            task += "\"hints\": {\"open_decisions\": [{\"key\": \"k\", \"verb\": \"needs-decision\", "
            task += "\"summary\": \"Which one?\"}]}}"
            tasks.append(task)
        }
        let many = "{\"schema\": \"fm-fleet-snapshot.v1\", \"backlog\": {\"present\": true, \"records\": []}, "
            + "\"tasks\": [\(tasks.joined(separator: ", "))]}"
        guard let crowded = decode(many) else { return fail("fixture: the crowded reading did not decode", &ok) }
        let states = VegapunkPreview.states(home: home, snapshot: crowded)
        let read = states.values.filter { isReady($0) }.count
        check(states.count == count, "fixture: every question's task has a state: \(states.count)", &ok)
        check(read == VegapunkPreview.maximumPreviews,
              "\(read) previews read, the cap is \(VegapunkPreview.maximumPreviews)", &ok)
        check(states["many-\(count - 1)"] == .unreadable(VegapunkPreview.Reason.tooMany),
              "and the one past it says why: \(String(describing: states["many-\(count - 1)"]))", &ok)
    }

    private static func checkTheSourceReadsPreviews(_ ok: inout Bool) {
        print("\n-- the source reads previews with the briefs, into the snapshot and onto the card --")
        let home = VegapunkSnapshotSelfTest.makeHome(script: VegapunkSnapshotSelfTest.successScript)
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let page = Data("<!doctype html><p>the lock screen, two ways</p>".utf8)
        let file = put(home, "data/grandline-lock-fix/preview.html", page)
        guard let json = previewJSON(task: "grandline-lock-fix", pointer: previewPointer(file.path)) else {
            return fail("fixture: the question's pointer did not make a reading", &ok)
        }
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: VegapunkSnapshotSelfTest.quick)
        source.refresh()
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited(json))
        VegapunkSnapshotSelfTest.spin { !source.isReading }
        guard case .read(let snapshot, _) = source.reading else {
            return fail("the source did not read the fixture: \(source.reading)", &ok)
        }
        let real = URL(fileURLWithPath: VegapunkPreview.resolved(file.path) ?? file.path)
        let expected = VegapunkPreviewState.ready(VegapunkPreviewDocument(data: page, url: real))
        check(snapshot.previews["grandline-lock-fix"] == expected,
              "the snapshot carries the page: \(String(describing: snapshot.previews["grandline-lock-fix"]))", &ok)
        let question = card(makeDesk(snapshot), "question:grandline-lock-fix:lock-copy")
        check(question?.preview == expected, "and the question's card shows it", &ok)
        let held = card(makeDesk(snapshot), "hold:grandline-palette-call")
        check(held?.preview == VegapunkPreviewState.none, "while the call with none says none", &ok)
        // The same reading decoded straight from the JSON read no file.
        if let direct = decode(json) {
            check(direct.preview(for: "grandline-lock-fix") == .unreadable(VegapunkPreview.Reason.notRead),
                  "a reading that skipped the source never reads as there", &ok)
        }
    }

    private static func checkThePreviewWalls(_ ok: inout Bool) {
        print("\n-- the walls, as words: the policy, the rules, the one URL and the one navigation --")
        let directives = VegapunkPreview.contentPolicy.components(separatedBy: "; ")
        let expected = ["default-src 'none'", "script-src 'unsafe-inline'", "style-src 'unsafe-inline'",
                        "img-src data:", "font-src data:", "media-src data:", "base-uri 'none'",
                        "form-action 'none'", "sandbox allow-scripts"]
        check(directives == expected, "the content policy is exactly the study's: \(directives)", &ok)
        for word in ["http", "file:", "blob:", "*", "unsafe-eval", "allow-same-origin", "allow-popups",
                     "allow-forms", "allow-top-navigation", "allow-modals"] {
            check(!VegapunkPreview.contentPolicy.contains(word), "the policy never names \(word)", &ok)
        }
        check(VegapunkPreview.responseHeaders["Content-Security-Policy"] == VegapunkPreview.contentPolicy,
              "and the page is served with it as a header", &ok)
        let rules = (try? JSONSerialization.jsonObject(with: Data(VegapunkPreview.contentRules.utf8)))
            as? [[String: [String: String]]] ?? []
        let blocked = rules.first.map { $0["trigger"]?["url-filter"] == ".*" && $0["action"]?["type"] == "block" }
        check(blocked == true, "the first content rule blocks every request: \(rules.first ?? [:])", &ok)
        let allowed = rules.dropFirst().compactMap { $0["trigger"]?["url-filter"] }
        let lifted = rules.dropFirst().allSatisfy { $0["action"]?["type"] == "ignore-previous-rules" }
        check(allowed == ["^grandline-preview:", "^data:"] && lifted,
              "and only the page's own scheme and inline data: are let back: \(allowed)", &ok)

        let document = VegapunkPreview.documentURL
        check(document.absoluteString == "grandline-preview://card/preview.html", "the page's one URL: \(document)", &ok)
        check(VegapunkPreview.isDocument(document), "is the document", &ok)
        let notDocuments = ["grandline-preview://card/preview.html?x=1", "grandline-preview://card/other.html",
                            "grandline-preview://other/preview.html", "https://card/preview.html",
                            "grandline-preview://card:8080/preview.html", "grandline-preview://me@card/preview.html",
                            "grandline-preview://card/preview.html#part"]
        for raw in notDocuments {
            guard let url = URL(string: raw) else { continue }
            check(!VegapunkPreview.isDocument(url), "\(raw) is not the document", &ok)
        }
        let navigations: [(String?, Bool, Bool, Bool)] = [
            ("grandline-preview://card/preview.html", true, false, true),
            ("grandline-preview://card/preview.html#world-2", true, false, true),
            ("grandline-preview://card/preview.html", false, false, false),
            ("grandline-preview://card/preview.html", true, true, false),
            ("http://127.0.0.1:9/away", true, false, false),
            ("about:blank", true, false, false),
            ("about:blank", false, false, false),
            ("about:srcdoc", false, false, false),
            ("file:///etc/hosts", true, false, false),
            ("data:text/html,<p>x</p>", true, false, false),
            (nil, true, false, false),
        ]
        for (raw, mainFrame, download, allowed) in navigations {
            let url = raw.flatMap { URL(string: $0) }
            let got = VegapunkPreview.allowsNavigation(to: url, mainFrame: mainFrame, download: download)
            check(got == allowed, "\(raw ?? "no URL") in \(mainFrame ? "its own frame" : "a frame inside")"
                  + "\(download ? " as a download" : ""): \(allowed ? "allowed" : "refused")", &ok)
        }
        let script = VegapunkPreview.documentStartScript
        for name in ["RTCPeerConnection", "webkitRTCPeerConnection", "'clipboard'", "'copy'", "'cut'", "'paste'",
                     "'click'", "'auxclick'", "'dispatchEvent'", "'attachShadow'", "mode: 'open'", "'setHTMLUnsafe'",
                     "'parseHTMLUnsafe'", "'write'", "'writeln'", "'open'"] {
            check(script.contains(name), "the document-start script takes \(name)", &ok)
        }
        // That it captures what it relies on before the page runs is a
        // behaviour, so the window suite's hostile page asserts it: it
        // replaces the prototypes the wall uses before it tries a link.
    }

    /// Source guards: what no behaviour check can see missing.
    private static func checkThePreviewSources(_ ok: inout Bool) {
        print("\n-- source guards: one load through the gate, no bridge, the page's keys are the page's --")
        guard let sources = ProductionSources.load(), let web = sources.file("VegapunkPreviewWebView.swift"),
              let section = sources.file("VegapunkPreviewSection.swift"),
              let cardView = sources.file("VegapunkCardView.swift") else {
            return fail("could not read the app's sources - the guards would pass vacuously", &ok)
        }
        let code = web.codeLines.joined(separator: "\n")
        let loads = web.codeLines.indices.filter { web.codeLines[$0].contains("self.load(URLRequest(url:") }
        check(loads.count == 1, "the web view has exactly one load: \(loads.count)", &ok)
        if let line = loads.first {
            let body = ProductionSources.enclosingFunction(web.codeLines, upTo: line)
            check(body.contains { $0.contains("NetworkGate.allowsOutOfProcessLoad(") },
                  "and it asks the network gate first", &ok)
        }
        let banned = ["loadFileURL(", "loadHTMLString(", "loadData(", "loadFileRequest(", "loadSimulatedRequest(",
                      "URLSession", "NetworkGate.shared", "NetworkGate.session(", "addScriptMessageHandler",
                      "WKScriptMessageHandler", "evaluateJavaScript", "callAsyncJavaScript", "WKWebsiteDataStore.default",
                      "allowFileAccessFromFileURLs", "allowingReadAccessTo"]
        for word in banned {
            check(!code.contains(word), "VegapunkPreviewWebView.swift never uses \(word)", &ok)
            check(!section.codeLines.joined(separator: "\n").contains(word),
                  "VegapunkPreviewSection.swift never uses \(word)", &ok)
        }
        check(code.range(of: #"\.add\([^)]*name:"#, options: .regularExpression) == nil,
              "no script message handler is added under any name", &ok)
        let required = ["websiteDataStore = .nonPersistent()", "setURLSchemeHandler(",
                        "javaScriptCanOpenWindowsAutomatically = false", "mediaTypesRequiringUserActionForPlayback = .all",
                        "allowsAirPlayForMediaPlayback = false", "isElementFullscreenEnabled = false",
                        "unregisterDraggedTypes()", "menu.removeAllItems()", "injectionTime: .atDocumentStart",
                        "forMainFrameOnly: false", "content.add(list)", "NSURLErrorCancelled"]
        for word in required {
            check(code.contains(word), "VegapunkPreviewWebView.swift still has \(word)", &ok)
        }
        // The rules go in before the load, inside the compile's callback.
        if let add = code.range(of: "content.add(list)"), let load = code.range(of: "self.loadDocument()") {
            check(add.upperBound <= load.lowerBound, "the rules are added before the page is loaded", &ok)
        } else {
            fail("the rules-then-load sequence is not where it was", &ok)
        }
        let keyLine = cardView.codeLines.first { $0.contains("let key = Self.commandDigit(event), ownsFocus") } ?? ""
        check(keyLine.contains("!previewSection.ownsFocus"),
              "the card's keys never fire while the preview has the focus: \(keyLine)", &ok)
    }
}

#endif
