// Grand Line - native macOS app.
//
// Vegapunk, Phase 3: the line to the first mate, headless
// (`FM_RUN_VEGAPUNK_LINE_TESTS`). No case runs a real firstmate script:
// every run goes to a fake runner, or to a stub `fm-inbox.sh` in a scratch
// home under the temporary folder (the only place `ExternalToolGuard` lets a
// suite run an `fm-*.sh`).
//
// What it pins:
//
//  1. **The receipts** (`fm-inbox-receipts.v1`): every field, an element
//     that cannot be read costing only itself, the schema checked first, and
//     a note listed twice read once.
//  2. **A note's receipt** (`fm-inbox-note.v1`), and the request ids and
//     thread bodies the page files notes under.
//  3. **Sending a note**: the argv, the words on stdin and never in argv,
//     the lock as the only gate (the answering setting stays off and does
//     not stop a note), what is refused before anything runs, and the
//     outcomes: exit 0 sent, exit 3 saved but not woken, a failure in the
//     script's words, a timeout unknown. One run per request id.
//  4. **A real run** of both halves through `Subprocess`, against the stub.
//  5. **The reader**: the cursor on the argv, the states kept apart
//     (GL-14), a failed read keeping the last receipts, the watchdog, a read
//     asked for during a read, and the cursor moving only forward. The
//     session: a desk that kept no cursor starts at the inbox's present, the
//     start never moves after, and a reply dealt with is kept as seen at
//     once.
//  6. **The watcher's inbox filter**, and the fleet stream ignoring the
//     inbox.
//  7. **`desk.json`**.
//  8. **The reducer**: the box's open rounds (no history, nothing the
//     captain dealt with), a card's thread, and the island's first mate,
//     never idle when the inbox is not known. The `Question:` marker, and
//     the answer quoting the question it answers.
//  9. **Dictation in the box**, against a fake engine and a fake clock: tap
//     to toggle, the refusals, a long talk cut at a pause into pieces with
//     the next piece starting when the last one's words land, the ceiling,
//     and the box giving up its wait while late words still go in.
// 10. **The Dictation key's route** to a focused box, held weakly.
// 11. **The page's send rules**: a request id kept while the words stay the
//     same (and across a relaunch, in the draft), what a send's outcome
//     keeps and says, and the box's notice about the inbox.
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import CoreServices
import Foundation

enum VegapunkLineSelfTest {

    static func run() -> Bool {
        let wasLocked = AppLockGate.shared.isLocked
        let wasOn = AppSettings.shared.vegapunkAnswersCalls
        defer {
            AppLockGate.shared.setLocked(wasLocked)
            AppSettings.shared.vegapunkAnswersCalls = wasOn
        }
        var ok = true
        let cases: [(inout Bool) -> Void] = [
            checkTheReceipts, checkAReceiptThatCannotBeRead, checkTheNoteReceipt, checkRequestIDsAndBodies,
            checkTheNoteArgv, checkTheNoteGates, checkWhatANoteRefuses, checkTheNoteOutcomes,
            checkOneRunPerRequest, checkARealNoteRun, checkTheReader, checkTheReaderStates, checkTheWatchdog,
            checkTheCursor, checkTheSession, checkARealRead, checkTheWatcherFilter, checkTheDeskStore, checkTheRounds,
            checkTheReplyCards, checkTheReplyRounds, checkTheThread, checkTheFirstMate, checkBoxDictation, checkWhatDictationRefuses,
            checkDictationInPieces, checkTheWaitForWords, checkWhereAPieceIsCut, checkTheDictationKey,
            checkTheDraftKeepsTheRequestID, checkTheSendRules,
        ]
        for each in cases {
            AppLockGate.shared.setLocked(false)
            // The setting a note must not need: off, as on a fresh install.
            AppSettings.shared.vegapunkAnswersCalls = false
            var caseOK = true
            each(&caseOK)
            ok = ok && caseOK
        }
        print(ok ? "VegapunkLineSelfTest: all checks passed" : "VegapunkLineSelfTest: FAILED")
        return ok
    }

    // MARK: Fixtures

    static let taskID = "grandline-palette-call"
    static let lineID = "grandline:vegapunk:line:0f8c1a2e-3b4d-4e5f-8a9b-0c1d2e3f4a5b"
    static let threadID = "grandline:vegapunk:thread:1a2b3c4d-5e6f-4a7b-8c9d-0e1f2a3b4c5d"

    /// Pending: a box note with a reply, a box note firstmate was not woken
    /// for, a thread note with no reply, a CLI note with no request id and
    /// an unknown wake. Taken: an older box note with a reply, and a note
    /// that is also still listed as pending. Plus one note and one reply
    /// that cannot be read.
    static let receiptsJSON = """
        {"schema": "fm-inbox-receipts.v1", "home": "x/home", "generated": "2026-12-18T10:00:00Z",
         "pending": [
           {"id": "1797600400-cli", "at": "2026-12-18T09:40:00Z", "source": "text", "request_id": null,
            "body": "from the shell", "acknowledged": false, "announced": null, "reply": null},
           {"id": "1797600300-thr", "at": "2026-12-18T09:30:00Z", "source": "text",
            "request_id": "\(threadID)",
            "body": "About \(taskID): Which palette?\\n\\nWhy warm and not cool?", "acknowledged": false,
            "announced": true, "reply": null},
           {"id": "1797600200-nwk", "at": "2026-12-18T09:20:00Z", "source": "text",
            "request_id": "grandline:vegapunk:line:nowake", "body": "wake up", "acknowledged": false,
            "announced": false, "reply": null},
           {"id": "1797600100-rep", "at": "2026-12-18T09:10:00Z", "source": "text", "request_id": "\(lineID)",
            "body": "ship the line\\ntoday", "acknowledged": false, "announced": true,
            "reply": {"id": "1797600100-rep", "at": "2026-12-18T09:15:00Z", "body": "On it.",
                      "cursor": "000000000007"}},
           {"at": "2026-12-18T09:00:00Z", "body": "no id, so it cannot be shown"},
           {"id": "1797600050-both", "at": "2026-12-18T09:05:00Z", "body": "listed twice",
            "acknowledged": false, "announced": true, "reply": null}
         ],
         "handled": [
           {"id": "1797600050-both", "at": "2026-12-18T09:05:00Z", "body": "listed twice",
            "acknowledged": true, "announced": true, "reply": null},
           {"id": "1797500000-old", "at": "2026-12-17T08:00:00Z", "source": "voice",
            "request_id": "grandline:vegapunk:line:old", "body": "an older one", "acknowledged": true,
            "announced": true,
            "reply": {"id": "1797500000-old", "at": "2026-12-17T08:05:00Z", "body": "Done yesterday.",
                      "cursor": "000000000003"}},
           {"id": "1797400000-bad", "at": "2026-12-16T08:00:00Z", "body": "a reply with no cursor",
            "acknowledged": true, "announced": true,
            "reply": {"id": "1797400000-bad", "body": "lost"}}
         ],
         "replies": [
           {"id": "1797600100-rep", "at": "2026-12-18T09:15:00Z", "body": "On it.", "cursor": "000000000007"},
           {"id": "1797500000-old", "at": "2026-12-17T08:05:00Z", "body": "Done yesterday.",
            "cursor": "000000000003"},
           {"id": "nocursor", "body": "skipped"}
         ],
         "reply_cursor": "000000000007",
         "omitted": [{"surface": "handled notes omitted by bound: 4", "reveal": "pass --all-handled"}]}
        """

    static func receipts() -> VegapunkInboxReceipts? {
        try? VegapunkInboxReceipts.decode(Data(receiptsJSON.utf8))
    }

    /// The first mate's replies to notes from the box (`VegapunkReplyCards`),
    /// all taken: one that asks something, one that asks nothing, and one in
    /// a card's thread, which stays there. The thread's is the newest.
    static let askID = "1797700100-ask"
    static let tellID = "1797700200-tell"
    static let askReply = "Happy to. Who reads it, and should it be a page or an artifact?"
    static let tellReply = "Yes. It went green at 10:05."
    static let replyReceiptsJSON = """
        {"schema": "fm-inbox-receipts.v1", "home": "x/home", "generated": "2026-12-19T10:30:00Z",
         "pending": [],
         "handled": [
           {"id": "1797700300-thr", "at": "2026-12-19T10:20:00Z", "source": "text", "request_id": "\(threadID)",
            "body": "About \(taskID): Which palette?\\n\\nWhy warm?", "acknowledged": true, "announced": true,
            "reply": {"id": "1797700300-thr", "at": "2026-12-19T10:25:00Z", "body": "Which one do you mean?",
                      "cursor": "000000000023"}},
           {"id": "\(tellID)", "at": "2026-12-19T10:10:00Z", "source": "text",
            "request_id": "grandline:vegapunk:line:2b3c4d5e-6f70-4a8b-9c0d-1e2f3a4b5c6d",
            "body": "Is the build green?", "acknowledged": true, "announced": true,
            "reply": {"id": "\(tellID)", "at": "2026-12-19T10:12:00Z", "body": "\(tellReply)",
                      "cursor": "000000000021"}},
           {"id": "\(askID)", "at": "2026-12-19T10:00:00Z", "source": "text",
            "request_id": "grandline:vegapunk:line:3c4d5e6f-7081-4b9c-8d0e-2f3a4b5c6d7e",
            "body": "Build a page for the release notes.", "acknowledged": true, "announced": true,
            "reply": {"id": "\(askID)", "at": "2026-12-19T10:05:00Z", "body": "\(askReply)",
                      "cursor": "000000000022"}}
         ],
         "replies": [
           {"id": "1797700300-thr", "at": "2026-12-19T10:25:00Z", "body": "Which one do you mean?",
            "cursor": "000000000023"},
           {"id": "\(askID)", "at": "2026-12-19T10:05:00Z", "body": "\(askReply)", "cursor": "000000000022"},
           {"id": "\(tellID)", "at": "2026-12-19T10:12:00Z", "body": "\(tellReply)", "cursor": "000000000021"}
         ],
         "reply_cursor": "000000000023"}
        """

    /// `replyReceiptsJSON` with the captain's answer to `askID` waiting,
    /// as `fm-inbox.sh` lists the note the reply card filed.
    static let answerNoteID = "1797700400-ans"
    static let answerWords = "The crew, as a page."
    static func answeredReceiptsJSON(requestID: String = VegapunkNoteRequest.answer(to: askID)) -> String {
        let body = "In answer to your reply on note \(askID): \(askReply)\\n\\n\(answerWords)"
        let note = #"{"id": "\#(answerNoteID)", "at": "2026-12-19T10:30:00Z", "source": "text", "#
            + #""request_id": "\#(requestID)", "body": "\#(body)", "acknowledged": false, "announced": true, "#
            + #""reply": null}"#
        return replyReceiptsJSON.replacingOccurrences(of: #""pending": []"#, with: #""pending": ["# + note + "]")
    }

    static func decoded(_ json: String) -> VegapunkInboxReceipts? {
        try? VegapunkInboxReceipts.decode(Data(json.utf8))
    }

    static func instant(_ text: String) -> Date {
        VegapunkTime.instant(text) ?? Date(timeIntervalSince1970: 0)
    }

    static func noteJSON(id: String = "1797600500-new", requestID: String = lineID, outcome: String = "created",
                         announced: String = "true") -> String {
        "{\"schema\":\"fm-inbox-note.v1\",\"outcome\":\"\(outcome)\",\"id\":\"\(id)\","
            + "\"request_id\":\"\(requestID)\",\"saved\":true,\"announced\":\(announced),"
            + "\"acknowledged\":false,\"path\":\"/x/state/inbox/\(id).note\"}\n"
    }

    /// The stub `fm-inbox.sh`. It records its argv and stdin in the home's
    /// `state/`, prints a note's receipt, and exits 3 while `state/nowake`
    /// exists or 1 while `state/refuse` does. `receipts` prints
    /// `state/receipts.json`.
    static let stubScript = """
        #!/bin/bash
        printf '%s\\n' "$@" > "$FM_HOME/state/inbox-argv.txt"
        case "$1" in
          note)
            cat > "$FM_HOME/state/inbox-stdin.txt"
            if [ -e "$FM_HOME/state/refuse" ]; then
              printf 'fm-inbox: refusing to queue an empty note\\n' >&2
              exit 1
            fi
            if [ -e "$FM_HOME/state/nowake" ]; then
              printf '{"schema":"fm-inbox-note.v1","outcome":"created","id":"1797600600-stub","request_id":"%s","saved":true,"announced":false,"acknowledged":false,"path":"x"}\\n' "$3"
              printf 'fm-inbox: note 1797600600-stub is saved at x but firstmate was NOT woken\\n' >&2
              exit 3
            fi
            printf '{"schema":"fm-inbox-note.v1","outcome":"created","id":"1797600600-stub","request_id":"%s","saved":true,"announced":true,"acknowledged":false,"path":"x"}\\n' "$3"
            ;;
          receipts) cat "$FM_HOME/state/receipts.json" ;;
          *) echo "fm-inbox: usage" >&2; exit 1 ;;
        esac
        """

    static func makeHome(stub: Bool = true) -> URL {
        let home = VegapunkSnapshotSelfTest.makeHome(script: nil)
        guard stub else { return home }
        let script = home.appendingPathComponent(VegapunkInboxLine.scriptPath)
        try? Data(stubScript.utf8).write(to: script)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return home
    }

    static func send(_ actions: VegapunkActions, _ note: VegapunkNote,
                     timeout: TimeInterval = 5) -> [VegapunkActions.NoteOutcome] {
        var outcomes: [VegapunkActions.NoteOutcome] = []
        actions.send(note) { outcomes.append($0) }
        VegapunkSnapshotSelfTest.spin(timeout: timeout) { !outcomes.isEmpty }
        VegapunkSnapshotSelfTest.spin(for: 0.05)
        return outcomes
    }

    static func scratchDesk() -> (URL, VegapunkDeskStore) {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fm-vegapunk-desk-\(UUID().uuidString)", isDirectory: true)
        return (folder, VegapunkDeskStore(directory: folder))
    }

    // MARK: 1 - the receipts

    private static func checkTheReceipts(_ ok: inout Bool) {
        print("\n-- the receipts, read leniently --")
        guard let receipts = receipts() else {
            fail("the fixture should decode", &ok)
            return
        }
        check(receipts.pending.count == 5, "a pending note with no id is skipped, the rest kept: \(receipts.pending.count)", &ok)
        check(receipts.handled.count == 3, "every taken note is kept: \(receipts.handled.count)", &ok)
        let bad = receipts.note(id: "1797400000-bad")
        check(bad != nil && bad?.reply == nil, "a reply with no cursor is dropped, its note kept", &ok)
        check(receipts.replies.map(\.cursor) == ["000000000003", "000000000007"],
              "replies are oldest first, and one with no cursor is skipped: \(receipts.replies.map(\.cursor))", &ok)
        check(receipts.replyCursor == "000000000007", "the reply cursor: \(receipts.replyCursor)", &ok)
        check(receipts.omitted == ["handled notes omitted by bound: 4"], "the bound's own words: \(receipts.omitted)", &ok)

        let notes = receipts.notes
        check(notes.map(\.id) == ["1797600400-cli", "1797600300-thr", "1797600200-nwk", "1797600100-rep",
                                  "1797600050-both", "1797500000-old", "1797400000-bad"],
              "every note once, newest first: \(notes.map(\.id))", &ok)
        check(notes.first { $0.id == "1797600050-both" }?.acknowledged == true,
              "a note listed as pending and taken is the taken one", &ok)
        let replied = receipts.note(id: "1797600100-rep")
        check(replied?.body == "ship the line\ntoday" && replied?.requestID == lineID && replied?.announced == true
                && replied?.reply?.body == "On it." && replied?.reply?.at == instant("2026-12-18T09:15:00Z"),
              "a note's fields: \(String(describing: replied))", &ok)
        let cli = receipts.note(id: "1797600400-cli")
        check(cli?.requestID == nil && cli?.announced == nil && cli?.source == "text",
              "no request id and an unknown wake read as nil, not as a value: \(String(describing: cli))", &ok)
        check(receipts.waiting.map(\.id) == ["1797600400-cli", "1797600300-thr", "1797600200-nwk"],
              "waiting is pending, untaken and unanswered: \(receipts.waiting.map(\.id))", &ok)
    }

    private static func checkAReceiptThatCannotBeRead(_ ok: inout Bool) {
        print("\n-- receipts that cannot be read, and the schema first --")
        func failure(_ text: String) -> VegapunkInboxFailure? {
            let result = VegapunkSnapshotSelfTest.exited(text)
            if case .failure(let failure) = VegapunkInboxLine.interpret(result, timeout: 15) { return failure }
            return nil
        }
        check(failure("not json at all") == .notJSON, "garbage is not JSON", &ok)
        check(failure("[1, 2]") == .notJSON, "a JSON list is not receipts", &ok)
        check(failure("{\"schema\": \"fm-inbox-receipts.v2\", \"pending\": []}") == .wrongSchema(found: "fm-inbox-receipts.v2"),
              "another schema is named", &ok)
        check(failure("{\"pending\": []}") == .wrongSchema(found: nil), "no schema is wrong too", &ok)
        let empty = VegapunkInboxLine.interpret(
            VegapunkSnapshotSelfTest.exited("{\"schema\": \"fm-inbox-receipts.v1\"}"), timeout: 15)
        if case .success(let receipts) = empty {
            check(receipts.notes.isEmpty && receipts.replyCursor.isEmpty, "the bare schema is an empty inbox", &ok)
        } else {
            fail("the bare schema should read, got \(empty)", &ok)
        }
        let refused = VegapunkInboxLine.interpret(
            VegapunkSnapshotSelfTest.exited("", stderr: "fm-inbox: required command not found: python3", status: 1),
            timeout: 15)
        check(refused == .failure(.exited(status: 1, message: "fm-inbox: required command not found: python3")),
              "a failed run says what the script said: \(refused)", &ok)
        let late = SubprocessResult(outcome: .timedOut, status: -1, stdoutData: Data(), stderrData: Data(), duration: 15)
        check(VegapunkInboxLine.interpret(late, timeout: 15) == .failure(.timedOut(seconds: 15)), "a timeout", &ok)
        check(VegapunkInboxLine.validCursor("000000000007") == "000000000007"
                && VegapunkInboxLine.validCursor("7") == nil && VegapunkInboxLine.validCursor("00000000000x") == nil
                && VegapunkInboxLine.validCursor("--all-replies") == nil,
              "a cursor is twelve digits and nothing else", &ok)
    }

    // MARK: 2 - the note's receipt, request ids and bodies

    private static func checkTheNoteReceipt(_ ok: inout Bool) {
        print("\n-- a note's receipt --")
        let created = VegapunkNoteReceipt.decode(Data(noteJSON().utf8))
        check(created?.id == "1797600500-new" && created?.saved == true && created?.announced == true
                && created?.replayed == false && created?.requestID == lineID,
              "created: \(String(describing: created))", &ok)
        let replay = VegapunkNoteReceipt.decode(Data(noteJSON(outcome: "replay", announced: "null").utf8))
        check(replay?.replayed == true && replay?.announced == nil, "a replay, with a wake not known", &ok)
        check(VegapunkNoteReceipt.decode(Data("{\"schema\":\"fm-inbox-receipts.v1\",\"id\":\"x\"}".utf8)) == nil,
              "another schema is not a note's receipt", &ok)
        check(VegapunkNoteReceipt.decode(Data("queued 1797600500-new".utf8)) == nil, "plain words are not one", &ok)
    }

    private static func checkRequestIDsAndBodies(_ ok: inout Bool) {
        print("\n-- request ids and thread bodies --")
        let line = VegapunkNoteRequest.line()
        let thread = VegapunkNoteRequest.thread()
        check(VegapunkNoteRequest.isValid(line) && VegapunkNoteRequest.isValid(thread) && line != VegapunkNoteRequest.line(),
              "a new id each time, each one firstmate takes: \(line)", &ok)
        check(!VegapunkNoteRequest.isThread(line) && VegapunkNoteRequest.isThread(thread)
                && !VegapunkNoteRequest.isThread(nil),
              "a thread id is told from a box id", &ok)
        let refused = ["", ".hidden", "has space", "a/b", String(repeating: "a", count: 129), "semi;colon"]
        check(refused.allSatisfy { !VegapunkNoteRequest.isValid($0) }
                && VegapunkNoteRequest.isValid(String(repeating: "a", count: 128)),
              "the script's own rule: 1 to 128 of A-Za-z0-9._:-, no leading dot", &ok)

        let body = VegapunkNoteBody.thread(taskID: taskID, headline: "Which palette?\nWarm or cool", words: "Why warm?\n\nThanks")
        check(body == "About \(taskID): Which palette? Warm or cool\n\nWhy warm?\n\nThanks",
              "the first line names the task, on one line: \(body)", &ok)
        let parsed = VegapunkNoteBody.parseThread(body)
        check(parsed?.taskID == taskID && parsed?.words == "Why warm?\n\nThanks",
              "and reads back to the task and the words: \(String(describing: parsed))", &ok)
        let bare = VegapunkNoteBody.thread(taskID: taskID, headline: "  ", words: "hello")
        check(bare == "About \(taskID)\n\nhello" && VegapunkNoteBody.parseThread(bare)?.words == "hello",
              "no headline, no colon", &ok)
        let long = VegapunkNoteBody.thread(taskID: taskID, headline: String(repeating: "h", count: 400), words: "w")
        let first = long.components(separatedBy: "\n").first ?? ""
        check(first.count <= "About \(taskID): ".count + VegapunkNoteBody.headlineLimit && first.hasSuffix("\u{2026}"),
              "a long headline is cut: \(first.count)", &ok)
        check(VegapunkNoteBody.parseThread("hello there") == nil
                && VegapunkNoteBody.parseThread("About --all: x\n\ny") == nil
                && VegapunkNoteBody.parseThread("About a:b\n\ny") == nil,
              "a body not written as a thread note is not read as one", &ok)
    }

    // MARK: 3 - sending a note

    private static func checkTheNoteArgv(_ ok: inout Bool) {
        print("\n-- the argv, and the words on stdin --")
        let home = makeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let runner = VegapunkSnapshotSelfTest.HeldRunner(answer: VegapunkSnapshotSelfTest.exited(noteJSON()))
        let actions = VegapunkActions(home: { home }, runner: runner.run)
        let words = "--all ship it; rm -rf /tmp/x\nand $HOME"
        let outcomes = send(actions, .line(words, requestID: lineID))
        let script = home.appendingPathComponent(VegapunkInboxLine.scriptPath).path
        let invocation = runner.invocations.first
        check(invocation?.executable == "/bin/bash"
                && invocation?.arguments == [script, "note", "--request-id", lineID, "--json", "-"]
                && invocation?.cwd == home && invocation?.extraEnv == ["FM_HOME": home.path]
                && invocation?.timeout == VegapunkActions.noteTimeout,
              "bash on the home's inbox script, note --request-id <id> --json -: \(String(describing: invocation))", &ok)
        check(invocation?.stdin == Data(words.utf8) && !(invocation?.arguments.contains(words) ?? true),
              "the words go on stdin, exactly, and never into argv", &ok)
        check(outcomes.count == 1, "one callback: \(outcomes)", &ok)

        let thread = VegapunkNote.thread("Why warm?", taskID: taskID, headline: "Which palette?", requestID: threadID)
        _ = send(actions, thread)
        let second = runner.invocations.dropFirst().first
        check(second?.stdin == Data("About \(taskID): Which palette?\n\nWhy warm?".utf8)
                && second?.arguments == [script, "note", "--request-id", threadID, "--json", "-"],
              "a thread note carries its task on the first line: \(String(describing: second?.stdin.map { String(decoding: $0, as: UTF8.self) }))", &ok)
        check(ExternalToolGuard.refusal(executable: "/bin/bash", arguments: invocation?.arguments ?? [], cwd: home) == nil,
              "a scratch home under the temporary folder may run", &ok)
        let moved = (invocation?.arguments ?? []).map { $0.replacingOccurrences(of: home.path, with: "/Users/nobody/firstmate") }
        check(ExternalToolGuard.refusal(executable: "/bin/bash", arguments: moved,
                                        cwd: URL(fileURLWithPath: "/Users/nobody/firstmate"))?.contains("fm-inbox.sh") == true,
              "and the same run against a real home is refused in a suite", &ok)
    }

    private static func checkTheNoteGates(_ ok: inout Bool) {
        print("\n-- the lock is a note's only gate --")
        let home = makeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let runner = VegapunkSnapshotSelfTest.HeldRunner(answer: VegapunkSnapshotSelfTest.exited(noteJSON()))
        let actions = VegapunkActions(home: { home }, runner: runner.run)
        AppLockGate.shared.setLocked(true)
        check(send(actions, .line("hello", requestID: lineID)) == [.refused(.locked)] && runner.invocations.isEmpty,
              "a locked app refuses, with nothing run", &ok)
        check(VegapunkActions.NoteRefusal.locked.message.contains("Unlock"), "and says to unlock", &ok)
        AppLockGate.shared.setLocked(false)
        check(!AppSettings.shared.vegapunkAnswersCalls, "the answering setting is off for this case", &ok)
        let sent = send(actions, .line("hello", requestID: lineID))
        check(runner.invocations.count == 1, "with answering off a note still runs: a note answers nothing: \(sent)", &ok)
        check(!AppSettings.shared.vegapunkAnswersCalls && VegapunkActions.gateRefusal() == .answeringOff,
              "and answering stays off, exactly as Phase 1 left it", &ok)
    }

    private static func checkWhatANoteRefuses(_ ok: inout Bool) {
        print("\n-- what a note refuses before anything runs --")
        let home = makeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let runner = VegapunkSnapshotSelfTest.HeldRunner(answer: VegapunkSnapshotSelfTest.exited(noteJSON()))
        let actions = VegapunkActions(home: { home }, runner: runner.run)
        check(send(actions, .line("  \n\t ", requestID: lineID)) == [.refused(.empty)], "only whitespace", &ok)
        let big = String(repeating: "x", count: VegapunkActions.noteMaximumBytes + 1)
        check(send(actions, .line(big, requestID: lineID))
                == [.refused(.tooLong(bytes: VegapunkActions.noteMaximumBytes + 1))], "over the bound", &ok)
        check(send(actions, .line("hi", requestID: "bad id")) == [.refused(.badRequestID("bad id"))], "a bad request id", &ok)
        check(send(actions, .thread("hi", taskID: "--all", headline: "x", requestID: threadID))
                == [.refused(.badTaskID("--all"))], "a task id that reads as a flag", &ok)
        check(runner.invocations.isEmpty, "and none of those ran", &ok)

        let nowhere = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("fm-no-home-\(UUID().uuidString)")
        let noHome = VegapunkActions(home: { nowhere }, runner: runner.run)
        check(send(noHome, .line("hi", requestID: lineID)) == [.refused(.noHome(path: nowhere.path))], "no home", &ok)
        let older = makeHome(stub: false)
        defer { VegapunkSnapshotSelfTest.remove(older) }
        let noScript = VegapunkActions(home: { older }, runner: runner.run)
        let path = older.appendingPathComponent(VegapunkInboxLine.scriptPath).path
        check(send(noScript, .line("hi", requestID: lineID)) == [.refused(.scriptMissing(path: path))]
                && runner.invocations.isEmpty, "an older firstmate with no inbox script", &ok)
    }

    private static func checkTheNoteOutcomes(_ ok: inout Bool) {
        print("\n-- only exit 0 is sent --")
        func outcome(_ result: SubprocessResult) -> VegapunkActions.NoteOutcome {
            VegapunkActions.noteOutcome(of: result, timeout: 30)
        }
        let receipt = VegapunkNoteReceipt.decode(Data(noteJSON().utf8))
        check(outcome(VegapunkSnapshotSelfTest.exited(noteJSON())) == .sent(receipt) && receipt != nil,
              "exit 0 is sent, with its receipt", &ok)
        check(outcome(VegapunkSnapshotSelfTest.exited("queued 1797600500-new")) == .sent(nil),
              "exit 0 with words this build cannot read is still sent: exit 0 is the authority", &ok)
        let saved = VegapunkNoteReceipt.decode(Data(noteJSON(announced: "false").utf8))
        let three = VegapunkSnapshotSelfTest.exited(noteJSON(announced: "false"),
                                                    stderr: "fm-inbox: note x is saved at y but firstmate was NOT woken",
                                                    status: 3)
        check(outcome(three) == .notWoken(saved), "exit 3 is saved but not woken: \(outcome(three))", &ok)
        let die = "fm-inbox: request id x is reserved but unreadable; retry the same request id"
        check(outcome(VegapunkSnapshotSelfTest.exited("", stderr: die, status: 1)) == .failed(message: die),
              "a refusal is shown as printed", &ok)
        check(outcome(VegapunkSnapshotSelfTest.exited("", status: 2)) == .failed(message: "fm-inbox.sh stopped with status 2."),
              "a silent failure names its status", &ok)
        let late = SubprocessResult(outcome: .timedOut, status: -1, stdoutData: Data(noteJSON().utf8),
                                    stderrData: Data(), duration: 30)
        if case .unknown(let message) = outcome(late) {
            check(message.contains("not known") && message.contains("30 seconds") && message.contains("safe"),
                  "a timeout is unknown, never sent, even with output: \(message)", &ok)
        } else {
            fail("a timeout reads as \(outcome(late))", &ok)
        }
        let launch = SubprocessResult(outcome: .launchFailed, status: -1, stdoutData: Data(),
                                      stderrData: Data("no such file".utf8), duration: 0)
        check(outcome(launch) == .failed(message: "fm-inbox.sh could not start (no such file)."), "a launch failure", &ok)
    }

    private static func checkOneRunPerRequest(_ ok: inout Bool) {
        print("\n-- one run per request id --")
        let home = makeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        let actions = VegapunkActions(home: { home }, runner: runner.run)
        var first: [VegapunkActions.NoteOutcome] = []
        actions.send(.line("hello", requestID: lineID)) { first.append($0) }
        check(actions.isSendingNote(lineID) && first.isEmpty, "the first is on its way", &ok)
        check(send(actions, .line("hello", requestID: lineID)) == [.refused(.busy)], "the same request again is refused", &ok)
        var other: [VegapunkActions.NoteOutcome] = []
        actions.send(.thread("why?", taskID: taskID, headline: "x", requestID: threadID)) { other.append($0) }
        check(runner.invocations.count == 2, "another note runs beside it", &ok)
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited(noteJSON()))
        VegapunkSnapshotSelfTest.spin { !first.isEmpty }
        check(first.count == 1 && !actions.isSendingNote(lineID), "it finishes once, and the id is free again", &ok)
        runner.complete(1, with: VegapunkSnapshotSelfTest.exited(noteJSON(requestID: threadID)))
        VegapunkSnapshotSelfTest.spin { !other.isEmpty }
    }

    // MARK: 4 - a real run

    private static func checkARealNoteRun(_ ok: inout Bool) {
        print("\n-- a real note through Subprocess, against a stub in a scratch home --")
        let home = makeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let actions = VegapunkActions(home: { home })
        func read(_ name: String) -> String? {
            try? String(contentsOf: home.appendingPathComponent("state/\(name)"), encoding: .utf8)
        }
        let words = "Ship the line today.\n\nNo crew needed\n"
        let sent = send(actions, .line(words, requestID: lineID), timeout: 20)
        check(sent.count == 1, "one outcome: \(sent)", &ok)
        if case .sent(let receipt)? = sent.first {
            check(receipt?.id == "1797600600-stub" && receipt?.requestID == lineID, "its receipt: \(String(describing: receipt))", &ok)
        } else {
            fail("the stub should have saved it: \(sent)", &ok)
        }
        check(read("inbox-argv.txt") == "note\n--request-id\n\(lineID)\n--json\n-\n",
              "the stub got the argv: \(String(describing: read("inbox-argv.txt")))", &ok)
        check(read("inbox-stdin.txt") == words, "and exactly the words on stdin: \(String(describing: read("inbox-stdin.txt")))", &ok)

        try? Data().write(to: home.appendingPathComponent("state/nowake"))
        let notWoken = send(actions, .line(words, requestID: lineID), timeout: 20)
        if case .notWoken(let receipt)? = notWoken.first {
            check(receipt?.announced == false, "exit 3 with its receipt", &ok)
        } else {
            fail("exit 3 should read as saved but not woken: \(notWoken)", &ok)
        }
        try? FileManager.default.removeItem(at: home.appendingPathComponent("state/nowake"))
        try? Data().write(to: home.appendingPathComponent("state/refuse"))
        let refused = send(actions, .line(words, requestID: lineID), timeout: 20)
        check(refused == [.failed(message: "fm-inbox: refusing to queue an empty note")],
              "exit 1 in the script's own words: \(refused)", &ok)
    }

    // MARK: 5 - the reader

    static let quick = VegapunkSnapshotSource.Timing(timeout: 20, watchdog: 30, settle: 0.2, spacing: 0, freshFor: 0)

    private static func checkTheReader(_ ok: inout Bool) {
        print("\n-- the reader's run --")
        let home = makeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        let line = VegapunkInboxLine(home: { home }, runner: runner.run, timing: quick)
        line.refresh()
        let script = home.appendingPathComponent(VegapunkInboxLine.scriptPath).path
        let invocation = runner.invocations.first
        check(invocation?.arguments == [script, "receipts"] && invocation?.cwd == home
                && invocation?.extraEnv == ["FM_HOME": home.path] && invocation?.stdin == nil
                && invocation?.timeout == quick.timeout,
              "receipts with no cursor before any reply was seen: \(String(describing: invocation))", &ok)
        check(line.reading == .reading && line.isReading, "a first read is .reading at once", &ok)
        line.refresh()
        check(runner.invocations.count == 1, "a refresh during a read waits for it", &ok)
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited(receiptsJSON))
        VegapunkSnapshotSelfTest.spin { !line.isReading }
        check(line.reading.receipts?.notes.count == 7 && line.reading.isCurrent, "the receipts land: \(line.reading)", &ok)
        // The refresh asked during the read is owed only while the page is
        // on screen (GL-13).
        VegapunkSnapshotSelfTest.spin(for: 0.4)
        check(runner.invocations.count == 1, "a hidden page does not read again", &ok)
    }

    private static func checkTheReaderStates(_ ok: inout Bool) {
        print("\n-- the states stay apart (GL-14) --")
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        let nowhere = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("fm-no-home-\(UUID().uuidString)")
        let noHome = VegapunkInboxLine(home: { nowhere }, runner: runner.run, timing: quick)
        check(noHome.reading == .notRead, "not read yet is its own state", &ok)
        noHome.refresh()
        check(noHome.reading == .noHome(path: nowhere.path) && runner.invocations.isEmpty, "no home", &ok)
        let older = makeHome(stub: false)
        defer { VegapunkSnapshotSelfTest.remove(older) }
        let noInbox = VegapunkInboxLine(home: { older }, runner: runner.run, timing: quick)
        noInbox.refresh()
        let path = older.appendingPathComponent(VegapunkInboxLine.scriptPath).path
        check(noInbox.reading == .noInbox(path: path) && runner.invocations.isEmpty,
              "an older firstmate with no inbox script, with nothing run: \(noInbox.reading)", &ok)

        let home = makeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let line = VegapunkInboxLine(home: { home }, runner: runner.run, timing: quick)
        line.refresh()
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited(receiptsJSON))
        VegapunkSnapshotSelfTest.spin { !line.isReading }
        let good = line.reading.receipts
        line.refresh()
        check(line.isReading && line.reading.receipts == good, "a refresh over good receipts keeps them while it runs", &ok)
        runner.complete(1, with: VegapunkSnapshotSelfTest.exited("", stderr: "fm-inbox: broken", status: 1))
        VegapunkSnapshotSelfTest.spin { !line.isReading }
        if case .failed(let failure, _, let last) = line.reading {
            check(failure == .exited(status: 1, message: "fm-inbox: broken") && last == good && good != nil,
                  "a failed refresh keeps the last receipts and says why", &ok)
        } else {
            fail("a failed refresh should read as failed, got \(line.reading)", &ok)
        }
        check(!line.reading.isCurrent, "and is not current", &ok)
    }

    private static func checkTheWatchdog(_ ok: inout Bool) {
        print("\n-- the watchdog, and a late answer from a settled pass --")
        let home = makeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        var timing = quick
        timing.watchdog = 0.4
        let line = VegapunkInboxLine(home: { home }, runner: runner.run, timing: timing)
        line.refresh()
        VegapunkSnapshotSelfTest.spin(timeout: 3) { !line.isReading }
        check(line.reading == .failed(.watchdog(seconds: 0), at: dateOf(line.reading), last: nil),
              "a read that never answers settles as failed: \(line.reading)", &ok)
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited(receiptsJSON))
        VegapunkSnapshotSelfTest.spin(for: 0.2)
        if case .failed = line.reading {
            check(true, "a late answer from the settled pass is dropped", &ok)
        } else {
            fail("a late answer replaced the watchdog's verdict: \(line.reading)", &ok)
        }
    }

    private static func dateOf(_ reading: VegapunkInboxReading) -> Date {
        if case .failed(_, let at, _) = reading { return at }
        return Date.distantPast
    }

    private static func checkTheCursor(_ ok: inout Bool) {
        print("\n-- the cursor: on the argv, kept, and only forward --")
        let home = makeHome()
        let (folder, desk) = scratchDesk()
        defer {
            VegapunkSnapshotSelfTest.remove(home)
            VegapunkSnapshotSelfTest.remove(folder)
        }
        let runner = VegapunkSnapshotSelfTest.HeldRunner(answer: VegapunkSnapshotSelfTest.exited(receiptsJSON))
        // A page used before: the desk kept a cursor, so a read alone moves
        // nothing (`checkTheSession` has a desk that kept none).
        desk.setReplyCursor("000000000001")
        let line = VegapunkInboxLine(home: { home }, runner: runner.run, timing: quick, desk: desk)
        line.markRepliesSeen()
        check(line.seenCursor == "000000000001" && desk.replyCursor == "000000000001", "nothing read, nothing seen",
              &ok)
        line.refresh()
        VegapunkSnapshotSelfTest.spin { !line.isReading }
        let firstRead: [String] = runner.invocations.last?.arguments ?? []
        check(line.seenCursor == "000000000001" && Array(firstRead.suffix(2)) == ["--after", "000000000001"],
              "a read passes the kept cursor and marks nothing seen by itself: \(firstRead)", &ok)
        line.markRepliesSeen()
        check(line.seenCursor == "000000000007" && desk.replyCursor == "000000000007",
              "leaving the page keeps the newest reply's cursor: \(desk.replyCursor)", &ok)
        line.refresh()
        VegapunkSnapshotSelfTest.spin { !line.isReading }
        let script = home.appendingPathComponent(VegapunkInboxLine.scriptPath).path
        check(runner.invocations.last?.arguments == [script, "receipts", "--after", "000000000007"],
              "the next read asks only for what came after: \(String(describing: runner.invocations.last?.arguments))", &ok)
        let relaunched = VegapunkInboxLine(home: { home }, runner: runner.run, timing: quick,
                                           desk: VegapunkDeskStore(directory: folder))
        check(relaunched.seenCursor == "000000000007", "and a relaunch starts from it", &ok)
        desk.setReplyCursor("000000000003")
        check(desk.replyCursor == "000000000007", "a cursor never moves back", &ok)
    }

    private static func checkTheSession(_ ok: inout Bool) {
        print("\n-- the session: a first launch starts at the present, and a dealt-with reply is kept --")
        let home = makeHome()
        let (folder, desk) = scratchDesk()
        let (emptyFolder, emptyDesk) = scratchDesk()
        defer {
            VegapunkSnapshotSelfTest.remove(home)
            VegapunkSnapshotSelfTest.remove(folder)
            VegapunkSnapshotSelfTest.remove(emptyFolder)
        }
        guard let receipts = receipts() else {
            fail("the fixture should decode", &ok)
            return
        }
        // firstmate pages `replies` oldest first, so its cursor can stop
        // short of the newest reply on a listed note.
        var paged = receipts
        paged.replyCursor = "000000000005"
        check(paged.newestReplyCursor == "000000000007" && receipts.newestReplyCursor == "000000000007"
                && VegapunkInboxReceipts().newestReplyCursor.isEmpty,
              "the newest reply is the newest on any listed note, past a paged cursor: \(paged.newestReplyCursor)", &ok)

        let runner = VegapunkSnapshotSelfTest.HeldRunner(answer: VegapunkSnapshotSelfTest.exited(receiptsJSON))
        let line = VegapunkInboxLine(home: { home }, runner: runner.run, timing: quick, desk: desk)
        check(line.seenCursor.isEmpty && line.sessionCursor.isEmpty, "a desk that kept nothing starts with no cursor",
              &ok)
        line.debugSettle(paged)
        let started = line.sessionCursor, seen = line.seenCursor, kept = desk.replyCursor
        check(started == "000000000007" && seen == started && kept == started,
              "its first good read starts the session at the inbox's present, and keeps it: \(started) \(kept)", &ok)
        let rounds = VegapunkLineModel.rounds(line.reading, sent: [], seenCursor: line.seenCursor,
                                              sessionCursor: line.sessionCursor, limit: 10)
        let replied = rounds.filter { if case .replied = $0.reply { return true } else { return false } }
        let offered = VegapunkReplyCards.offer(line.reading.receipts, seenCursor: line.seenCursor, offeredCursor: "",
                                               settled: [])
        check(replied.isEmpty && offered.noteID == nil && rounds.map(\.id) == ["1797600200-nwk", "1797600400-cli"],
              "so no reply from before the launch sits in the box or opens by itself: \(rounds.map(\.id))", &ok)

        // A reply after the launch is this session's, and stays until it is
        // dealt with, new or not.
        let late = #"{"id": "1797600950-late", "at": "2026-12-18T09:58:00Z", "source": "text", "#
            + #""request_id": "grandline:vegapunk:line:late", "body": "and the sea?", "acknowledged": true, "#
            + #""announced": true, "reply": {"id": "1797600950-late", "at": "2026-12-18T09:59:00Z", "#
            + #""body": "Calm.", "cursor": "000000000009"}}, "#
        let laterJSON = receiptsJSON.replacingOccurrences(of: #""handled": ["#, with: #""handled": ["# + late)
            .replacingOccurrences(of: #""reply_cursor": "000000000007""#, with: #""reply_cursor": "000000000009""#)
        guard let later = decoded(laterJSON) else {
            fail("fixture: the later receipts should decode", &ok)
            return
        }
        line.debugSettle(later)
        let newRound = VegapunkLineModel.rounds(line.reading, sent: [], seenCursor: line.seenCursor,
                                                sessionCursor: line.sessionCursor).last
        let newID: String = newRound?.id ?? ""
        let expectedReply = VegapunkRound.Reply.replied("Calm.", at: instant("2026-12-18T09:59:00Z"), isNew: true)
        let newIsNew: Bool = newRound?.reply == expectedReply
        check(line.sessionCursor == started && newID == "1797600950-late" && newIsNew,
              "a later read never moves the start, and a reply after it is in the box, new: \(newID)", &ok)
        line.markRepliesSeen()
        let stillThere: String = VegapunkLineModel.rounds(line.reading, sent: [], seenCursor: line.seenCursor,
                                                          sessionCursor: line.sessionCursor).last?.id ?? ""
        check(line.seenCursor == "000000000009" && line.sessionCursor == started && stillThere == "1797600950-late",
              "leaving the page marks it seen and keeps its round for the session", &ok)

        // Got it or an answer keeps one reply as seen, at once and forward
        // only.
        line.markReplySeen("000000000008")
        line.markReplySeen("not a cursor")
        check(line.seenCursor == "000000000009" && desk.replyCursor == "000000000009",
              "an older cursor or no cursor moves nothing", &ok)
        line.markReplySeen("000000000010")
        check(line.seenCursor == "000000000010" && desk.replyCursor == "000000000010",
              "a newer one is kept on the desk at once: \(desk.replyCursor)", &ok)

        // The next launch starts where this one left the desk.
        let relaunched = VegapunkInboxLine(home: { home }, runner: runner.run, timing: quick,
                                           desk: VegapunkDeskStore(directory: folder))
        relaunched.debugSettle(later)
        let history = VegapunkLineModel.rounds(relaunched.reading, sent: [], seenCursor: relaunched.seenCursor,
                                               sessionCursor: relaunched.sessionCursor, limit: 10)
        check(relaunched.sessionCursor == "000000000010" && !history.contains { $0.id == "1797600950-late" },
              "a relaunch starts from the kept cursor, and the last session's replies are history: "
                + "\(history.map(\.id))", &ok)

        // An inbox with no reply yet starts before the first one.
        let empty = VegapunkInboxLine(home: { home }, runner: runner.run, timing: quick, desk: emptyDesk)
        empty.debugSettle(VegapunkInboxReceipts())
        check(empty.sessionCursor == VegapunkInboxLine.noReplyCursor
                && emptyDesk.replyCursor == VegapunkInboxLine.noReplyCursor
                && VegapunkInboxLine.receiptsArguments(after: empty.seenCursor)
                    == ["receipts", "--after", VegapunkInboxLine.noReplyCursor],
              "an inbox with no reply starts at \(VegapunkInboxLine.noReplyCursor), so its first reply is new", &ok)

        // A line with no desk (a suite's) starts nowhere: every reply is
        // this session's.
        let deskless = VegapunkInboxLine(home: { home }, runner: runner.run, timing: quick)
        deskless.debugSettle(receipts)
        check(deskless.sessionCursor.isEmpty && deskless.seenCursor.isEmpty,
              "with no desk nothing is started or seen by a read", &ok)
    }

    private static func checkARealRead(_ ok: inout Bool) {
        print("\n-- a real read through Subprocess, against the stub --")
        let home = makeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        try? Data(receiptsJSON.utf8).write(to: home.appendingPathComponent("state/receipts.json"))
        let line = VegapunkInboxLine(home: { home }, timing: quick)
        line.refresh()
        VegapunkSnapshotSelfTest.spin(timeout: 20) { !line.isReading }
        check(line.reading.receipts?.notes.count == 7, "the stub's receipts were read: \(line.reading)", &ok)
        let argv = try? String(contentsOf: home.appendingPathComponent("state/inbox-argv.txt"), encoding: .utf8)
        check(argv == "receipts\n", "it ran receipts: \(String(describing: argv))", &ok)
    }

    // MARK: 6 - the watcher

    private static func checkTheWatcherFilter(_ ok: inout Bool) {
        print("\n-- the watcher's inbox filter --")
        let state = "/private/var/home/state"
        func inbox(_ paths: [String], _ flags: [FSEventStreamEventFlags] = []) -> Bool {
            FleetStateWatcher.isInboxRelevant(paths: paths, flags: flags.isEmpty ? paths.map { _ in 0 } : flags,
                                              stateDirectory: state)
        }
        check(inbox(["\(state)/inbox/1797600500-new.note"]), "a new note counts", &ok)
        check(inbox(["\(state)/inbox/handled/1797600500-new.note"]), "a taken note counts", &ok)
        check(inbox(["\(state)/inbox/.replies/1797600500-new"]), "a reply counts, under its dot folder", &ok)
        check(!inbox(["\(state)/inbox/.staging-AbC123", "\(state)/inbox/.replies/.seq-x", "\(state)/inbox/.replies.lock"]),
              "a staging file, the counter and the lock do not", &ok)
        check(!inbox(["\(state)/grandline-x.status", "\(state)/inboxes/x.note"]), "nothing outside state/inbox counts", &ok)
        let rescan = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs)
        check(inbox(["\(state)/.lock"], [rescan]), "a dropped stream counts", &ok)
        check(!FleetStateWatcher.isRelevant(paths: ["\(state)/inbox/1797600500-new.note"], flags: [0],
                                            stateDirectory: state, knownTaskIDs: ["inbox", "grandline-x"]),
              "the fleet's own stream ignores the inbox, so a note never re-reads the fleet snapshot", &ok)
    }

    // MARK: 7 - desk.json

    private static func checkTheDeskStore(_ ok: inout Bool) {
        print("\n-- desk.json --")
        let (folder, desk) = scratchDesk()
        defer { VegapunkSnapshotSelfTest.remove(folder) }
        check(desk.url.lastPathComponent == "desk.json" && desk.replyCursor.isEmpty, "a fresh desk has no cursor", &ok)
        desk.setReplyCursor("not a cursor")
        check(!FileManager.default.fileExists(atPath: desk.url.path), "a value that is not a cursor is not written", &ok)
        desk.setReplyCursor("000000000012")
        let mode = (try? FileManager.default.attributesOfItem(atPath: desk.url.path)[.posixPermissions] as? NSNumber)?.intValue
        check(VegapunkDeskStore(directory: folder).replyCursor == "000000000012" && mode == 0o600,
              "kept, 0600, and read back: \(String(describing: mode))", &ok)
        try? Data("{\"version\": 1}".utf8).write(to: desk.url)
        check(VegapunkDeskStore(directory: folder).replyCursor.isEmpty, "a file from another build reads with a default", &ok)
        try? Data("{{{ not json".utf8).write(to: desk.url)
        let broken = VegapunkDeskStore(directory: folder)
        let backups = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix("desk.json.corrupt-") }
        check(broken.replyCursor.isEmpty && !backups.isEmpty, "a file that will not decode is copied aside first: \(backups)", &ok)
    }

    // MARK: 8 - the reducer

    private static func checkTheRounds(_ ok: inout Bool) {
        print("\n-- the message box: what is still open, and no history --")
        guard let receipts = receipts() else {
            fail("the fixture should decode", &ok)
            return
        }
        let reading = VegapunkInboxReading.read(receipts, at: instant("2026-12-18T10:00:00Z"))
        // The session started at cursor 3: "old"'s reply came before it, and
        // "rep"'s after it.
        let session = "000000000003"
        let rounds = VegapunkLineModel.rounds(reading, sent: [], seenCursor: session, sessionCursor: session)
        check(rounds.map(\.id) == ["1797600200-nwk", "1797600400-cli"],
              "the newest two, oldest first, with the thread's note left to its card: \(rounds.map(\.id))", &ok)
        check(rounds.first?.reply == .notWoken && rounds.last?.reply == .waiting,
              "not woken and waiting are told apart: \(rounds.map(\.reply))", &ok)

        let all = VegapunkLineModel.rounds(reading, sent: [], seenCursor: session, sessionCursor: session, limit: 10)
        let shown = all.map(\.id)
        check(shown == ["1797600100-rep", "1797600200-nwk", "1797600400-cli"],
              "open rounds only: this session's reply and the notes the first mate has not taken: \(shown)", &ok)
        check(all.first?.reply == .replied("On it.", at: instant("2026-12-18T09:15:00Z"), isNew: true),
              "a reply past the cursor is new", &ok)
        check(!shown.contains("1797500000-old"),
              "a reply from before the session is history, and the box does not keep it", &ok)
        check(!shown.contains("1797600050-both") && !shown.contains("1797400000-bad"),
              "a note the first mate read, sent from somewhere else, is not open either", &ok)
        check(!shown.contains("1797600300-thr"), "a thread note never sits above the box", &ok)
        let seenLater = VegapunkLineModel.rounds(reading, sent: [], seenCursor: "000000000007", sessionCursor: session,
                                                 limit: 10)
        check(seenLater.first?.id == "1797600100-rep"
                && seenLater.first?.reply == .replied("On it.", at: instant("2026-12-18T09:15:00Z"), isNew: false),
              "leaving the page and coming back takes away new, and keeps the round: \(seenLater.map(\.id))", &ok)

        // Got it, or an answer, settles a reply: its round goes.
        let settled = VegapunkLineModel.rounds(reading, sent: [], seenCursor: session, sessionCursor: session,
                                               settled: ["1797600100-rep"], limit: 10)
        check(settled.map(\.id) == ["1797600200-nwk", "1797600400-cli"],
              "a reply the captain dealt with leaves the box: \(settled.map(\.id))", &ok)

        // A note this page sent: in the box until the receipts list it, and
        // as Read by the first mate after, for this session.
        let sent = VegapunkSentNote(requestID: "grandline:vegapunk:line:fresh", words: "fresh one", taskID: nil,
                                    at: instant("2026-12-18T09:50:00Z"), noteID: "1797600900-new", notWoken: false)
        let listed = VegapunkSentNote(requestID: lineID, words: "ship the line\ntoday", taskID: nil,
                                      at: instant("2026-12-18T09:10:00Z"), noteID: nil, notWoken: false)
        let mixed = VegapunkLineModel.rounds(reading, sent: [sent, listed], seenCursor: session,
                                             sessionCursor: session)
        check(mixed.last?.words == "fresh one" && mixed.last?.reply == .waiting,
              "a sent note the receipts do not list yet is the newest round: \(mixed.map(\.id))", &ok)
        let read = VegapunkSentNote(requestID: "grandline:vegapunk:line:both", words: "listed twice", taskID: nil,
                                    at: instant("2026-12-18T09:05:00Z"), noteID: "1797600050-both", notWoken: false)
        let mine = VegapunkLineModel.rounds(reading, sent: [read], seenCursor: session, sessionCursor: session,
                                            limit: 10)
        check(mine.first { $0.id == "1797600050-both" }?.reply == .read,
              "a note this page sent this session, which the first mate read, says so: \(mine.map(\.id))", &ok)
        let taken = VegapunkInboxNote(id: "1797600060-took", at: instant("2026-12-18T09:06:00Z"), source: "text",
                                      requestID: "grandline:vegapunk:line:took", body: "taken", acknowledged: true,
                                      announced: true, reply: nil)
        let byRequest = VegapunkInboxReading.read(VegapunkInboxReceipts(handled: [taken]), at: Date())
        let tookSent = VegapunkSentNote(requestID: "grandline:vegapunk:line:took", words: "taken", taskID: nil,
                                        at: instant("2026-12-18T09:06:00Z"), noteID: nil, notWoken: false)
        check(VegapunkLineModel.rounds(byRequest, sent: [tookSent], seenCursor: "", sessionCursor: "").map(\.id)
                == ["1797600060-took"]
                && VegapunkLineModel.rounds(byRequest, sent: [], seenCursor: "", sessionCursor: "").isEmpty,
              "its request id is enough to say it was sent here, and with no send it is history", &ok)
        let both = VegapunkLineModel.rounds(reading, sent: [listed], seenCursor: "", sessionCursor: "", limit: 10)
        check(both.filter { $0.words == "ship the line\ntoday" }.count == 1,
              "a sent note the receipts list is shown once, as firstmate has it", &ok)
        check(VegapunkLineModel.rounds(.notRead, sent: [], seenCursor: "", sessionCursor: "").isEmpty,
              "nothing read is no rounds, not a made-up one", &ok)
    }

    /// Times and days as a suite pins them: UTC, and the British day.
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()

    static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = utc.timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func day(_ date: Date) -> String {
        VegapunkReplyCards.day(date, calendar: utc, locale: Locale(identifier: "en_GB"))
    }

    private static func checkTheReplyCards(_ ok: inout Bool) {
        print("\n-- the first mate's replies, as cards --")
        for text in ["Which one?", "Done.\nWhat next?", "Is it the blue one (or the red?)",
                     "Is it?\u{201D} she said.", "Should it be a page?  "] {
            check(VegapunkReplyCards.asks(text), "\(text.debugDescription) asks something", &ok)
        }
        for text in ["Ship it.", "See https://example.test/page?a=1 for it.", "", "Why?not", "Done!"] {
            check(!VegapunkReplyCards.asks(text), "\(text.debugDescription) asks nothing", &ok)
        }
        // The convention: a line marked Question: asks, with or without a
        // question mark. This one has none, as the ask the captain could not
        // answer had none.
        let markedAsk = "Got it, a one-page summary. I will start from the last tag.\n"
            + "Question: Reply here if you want a different range, otherwise say go."
        check(!markedAsk.contains("?"), "fixture: the marked ask has no question mark", &ok)
        for text in [markedAsk, "question: say go", "  QUESTION:say go", "Done.\n\tQuestion: go or wait",
                     "Question:"] {
            check(VegapunkReplyCards.asks(text), "\(text.debugDescription) is marked, so it asks", &ok)
        }
        for text in ["My question: none, say go.", "Questions: none.", "Question - say go.", "Q: say go."] {
            check(!VegapunkReplyCards.asks(text), "\(text.debugDescription) is not marked, and asks nothing", &ok)
        }
        let marked: [String] = VegapunkReplyCards.markedQuestions(in: markedAsk + "\nquestion:  and this one  ")
        check(marked == ["Reply here if you want a different range, otherwise say go.", "and this one"],
              "each marked line gives its question, label and blanks off: \(marked)", &ok)
        // The box's one line for a carded reply is its question.
        let line: String = VegapunkReplyCards.boxLine(markedAsk)
        check(line == "Reply here if you want a different range, otherwise say go.",
              "a marked reply's round shows its question on its one line: \(line)", &ok)
        for text in ["It is done.\nMore.", "Done.\nQuestion:", "Should I start on it now?"] {
            let kept: String = VegapunkReplyCards.boxLine(text)
            check(kept == text, "a reply that marks no question is shown as written: \(kept.debugDescription)", &ok)
        }
        for id in [askID, "1797843374-xuvyK5", "a.b_c-1", String(repeating: "7", count: 64)] {
            check(VegapunkReplyCards.isNoteID(id), "\(id) is a note id", &ok)
        }
        for id in ["", ".", "..", "../state/x", "a b", "a:b", String(repeating: "7", count: 65)] {
            check(!VegapunkReplyCards.isNoteID(id), "\(id.debugDescription) is no note id", &ok)
        }

        // The answer's request id names the note, and firstmate takes it.
        let request = VegapunkNoteRequest.answer(to: askID)
        let prefix = VegapunkNoteRequest.answerPrefix + askID + ":"
        check(request.hasPrefix(prefix) && VegapunkNoteRequest.isValid(request), "an answer's request id names the note "
                + "it answers, and firstmate takes it: \(request)", &ok)
        let named: String = VegapunkNoteRequest.answeredNoteID(request) ?? ""
        check(VegapunkNoteRequest.isAnswer(request) && !VegapunkNoteRequest.isThread(request) && named == askID,
              "and it gives the note back: \(named)", &ok)
        let longest = VegapunkNoteRequest.answer(to: String(repeating: "7", count: 64))
        check(VegapunkNoteRequest.isValid(longest), "the longest note id still makes one firstmate takes: \(longest.count)",
              &ok)
        for other in [VegapunkNoteRequest.line(), VegapunkNoteRequest.thread(), VegapunkNoteRequest.answerPrefix,
                      VegapunkNoteRequest.answerPrefix + "../x:1", nil] {
            check(VegapunkNoteRequest.answeredNoteID(other) == nil, "\(String(describing: other)) names no note", &ok)
        }

        // Its body says which note, then the captain's words.
        let body = VegapunkNoteBody.answer(noteID: askID, reply: askReply, words: "The crew.\nA page.")
        check(body == "In answer to your reply on note \(askID): \(askReply)\n\nThe crew.\nA page.",
              "the first line names the note and the reply: \(body.debugDescription)", &ok)
        let parsedID: String = VegapunkNoteBody.parseAnswer(body)?.noteID ?? ""
        let parsedWords: String = VegapunkNoteBody.parseAnswer(body)?.words ?? ""
        check(parsedID == askID && parsedWords == "The crew.\nA page.", "and reads back", &ok)
        let long = VegapunkNoteBody.answer(noteID: askID, reply: String(repeating: "x", count: 300) + "\nmore",
                                           words: "w")
        let firstLine = long.components(separatedBy: "\n").first ?? ""
        let lead: String = VegapunkNoteBody.answerLead + askID + ": "
        let longestLine: Int = lead.count + VegapunkNoteBody.headlineLimit
        let longWords: String = VegapunkNoteBody.parseAnswer(long)?.words ?? ""
        check(firstLine.count == longestLine && firstLine.hasSuffix("\u{2026}") && longWords == "w",
              "a long reply is cut to its first line's first \(VegapunkNoteBody.headlineLimit): \(firstLine.count)", &ok)
        // A marked reply is quoted by its question, not its first line.
        let quoted = VegapunkNoteBody.answer(noteID: askID, reply: markedAsk, words: "Go.")
        check(quoted == "In answer to your reply on note \(askID): Reply here if you want a different range, "
                + "otherwise say go.\n\nGo.",
              "an answer to a marked reply quotes the question it answers: \(quoted.debugDescription)", &ok)
        let emptyMark = VegapunkNoteBody.answer(noteID: askID, reply: "Done.\nQuestion:", words: "w")
        check(emptyMark == "In answer to your reply on note \(askID): Done.\n\nw",
              "an empty mark falls back to the first line: \(emptyMark.debugDescription)", &ok)
        let bare = VegapunkNoteBody.answer(noteID: askID, reply: "  ", words: "w")
        let bareExpected: String = VegapunkNoteBody.answerLead + askID + "\n\nw"
        let bareWords: String = VegapunkNoteBody.parseAnswer(bare)?.words ?? ""
        check(bare == bareExpected && bareWords == "w",
              "a reply with no words is named by its note alone: \(bare.debugDescription)", &ok)
        check(VegapunkNoteBody.parseAnswer("In answer to your reply on note ../x: y\n\nw") == nil
                && VegapunkNoteBody.parseAnswer("In answer to your reply on note \(askID)x y") == nil
                && VegapunkNoteBody.parseAnswer("plain words") == nil,
              "a body not written that way is no answer", &ok)

        // The note: words on stdin, never in argv, and a bad note refused.
        let note = VegapunkNote.answer(answerWords, noteID: askID, reply: askReply)
        let noteBody: String = VegapunkNoteBody.answer(noteID: askID, reply: askReply, words: answerWords)
        let noteNamed: String = VegapunkNoteRequest.answeredNoteID(note.requestID) ?? ""
        check(note.body == noteBody && noteNamed == askID && note.taskID == nil,
              "an answer is a note that names the note it answers, about no task", &ok)
        let argv: [String] = ["note", "--request-id", note.requestID, "--json", "-"]
        check(note.arguments == argv && VegapunkActions.validate(note) == nil,
              "and runs like the box's, with the body on stdin: \(note.arguments)", &ok)
        let hostile = VegapunkNote.answer("w", noteID: "../x", reply: askReply, requestID: VegapunkNoteRequest.line())
        check(VegapunkActions.validate(hostile) == .badNoteID("../x"), "a note id firstmate never writes is refused", &ok)

        guard let receipts = decoded(replyReceiptsJSON), let answered = decoded(answeredReceiptsJSON()) else {
            fail("the reply fixtures should decode", &ok)
            return
        }
        let noon = instant("2026-12-19T12:00:00Z")
        check(VegapunkReplyCards.day(noon, calendar: utc, locale: Locale(identifier: "en_GB")) == "19 December"
                && VegapunkReplyCards.day(noon, calendar: utc, locale: Locale(identifier: "en_US")) == "December 19",
              "the poster's day is written as the captain's locale writes one", &ok)

        // A reply that asks: a decision, tied to the note. (Each check
        // compares plain values: CI's compiler gives up on long chains of
        // optionals.)
        guard let card = VegapunkReplyCards.card(noteID: askID, receipts: receipts, answered: [], clock: clock,
                                                 day: day) else {
            fail("a replied note should make a card", &ok)
            return
        }
        let kind: VegapunkCardKind = card.kind
        check(card.id == "reply:\(askID)" && card.taskID == askID && kind == VegapunkCardKind.decision,
              "a reply that asks is a decision, tied to the note: \(card.id) \(kind)", &ok)
        check(card.headline == VegapunkReplyCards.askHeadline && card.body == askReply,
              "its headline says it asks, over the reply: \(card.headline)", &ok)
        let youAsked: String = card.youAsked ?? "", askedAt: String = card.youAskedAt ?? ""
        let poster: String = card.posterDetail ?? ""
        check(youAsked == "Build a page for the release notes." && askedAt == "10:00" && poster == "19 December, 10:05",
              "the captain's note under You asked, with when, and the poster dated by the reply: \(poster)", &ok)
        let roles: [VegapunkCardAction.Role] = card.actions.map(\.role)
        let titles: [String] = card.actions.map(\.title)
        check(roles == [VegapunkCardAction.Role.notNow, VegapunkCardAction.Role.answerNote]
                && titles == ["Not now", "Send the answer"],
              "Not now, then Send the answer: \(titles)", &ok)
        let keys: [Int] = card.actions.indices.compactMap { card.key(ofActionAt: $0) }
        check(keys == [2, 1], "on \u{2318}2 and \u{2318}1, as the study's: \(keys)", &ok)
        check(card.takesAnswer && !card.answersCall && !card.chats,
              "its answer is a note, so the answering setting never gates it, and it has no thread", &ok)
        let expected = VegapunkCardReply(noteID: askID, words: askReply, asks: true, answered: false)
        let closing: String = card.closing ?? ""
        check(card.draftKey == "reply:\(askID)" && closing == VegapunkReplyCards.asksClosing
                && card.reply == expected && card.questions.isEmpty,
              "its draft is the reply's own, and it says where the answer goes", &ok)

        // Lettered options are picks, as a call's are.
        let options = "Which should it be? (a) a page (recommended) (b) an artifact"
        let optioned = decoded(replyReceiptsJSON.replacingOccurrences(of: askReply, with: options))
        let picks = VegapunkReplyCards.card(noteID: askID, receipts: optioned, answered: [], clock: clock, day: day)
        let questions: [VegapunkQuestion] = picks?.questions ?? []
        let optionCount: Int = questions.first?.options.count ?? 0
        let proposed: Int = questions.first?.proposedIndex ?? -1
        check(questions.count == 1 && optionCount == 2 && proposed == 0,
              "a reply with lettered options offers them as picks: \(questions)", &ok)
        // A marked question's options are picks too, its prompt without the
        // label, and the card keeps the reply as it was written.
        let markedOptions = "Question: Which should it be, (a) a page or (b) an artifact"
        let markedReceipts = decoded(replyReceiptsJSON.replacingOccurrences(of: askReply, with: markedOptions))
        let markedCard = VegapunkReplyCards.card(noteID: askID, receipts: markedReceipts, answered: [], clock: clock,
                                                 day: day)
        let markedKind: VegapunkCardKind = markedCard?.kind ?? .note
        let markedPrompt: String = markedCard?.questions.first?.prompt ?? ""
        let markedPicks: Int = markedCard?.questions.first?.options.count ?? 0
        let markedBody: String = markedCard?.body ?? ""
        check(markedKind == .decision && markedPicks == 2 && markedPrompt == "Which should it be"
                && markedBody == markedOptions,
              "a marked question is a decision, its options picks and its prompt unlabelled: \(markedPrompt)", &ok)

        // A reply that asks nothing: a note.
        if let told = VegapunkReplyCards.card(noteID: tellID, receipts: receipts, answered: [], clock: clock,
                                              day: day) {
            let toldKind: VegapunkCardKind = told.kind
            let toldClosing: String = told.closing ?? ""
            let toldAsks: Bool = told.reply?.asks ?? true
            check(toldKind == VegapunkCardKind.note && told.actions.isEmpty && !told.takesAnswer && !toldAsks,
                  "a reply that asks nothing is a note, with nothing to press: \(toldKind)", &ok)
            check(told.headline == VegapunkReplyCards.answerHeadline && toldClosing == VegapunkReplyCards.noteClosing
                    && told.body == tellReply,
                  "it says the first mate answered, and that a note asks nothing", &ok)
        } else {
            fail("a reply that asks nothing should make a card", &ok)
        }

        // Answered, this session or in the receipts: a note that says so.
        let thisSession = VegapunkReplyCards.card(noteID: askID, receipts: receipts, answered: [askID], clock: clock,
                                                  day: day)
        let inTheReceipts = VegapunkReplyCards.card(noteID: askID, receipts: answered, answered: [], clock: clock,
                                                    day: day)
        for (what, made) in [("this session", thisSession), ("in the receipts", inTheReceipts)] {
            guard let made else {
                fail("a question answered \(what) should still make a card", &ok)
                continue
            }
            let madeKind: VegapunkCardKind = made.kind
            let madeClosing: String = made.closing ?? ""
            let isAnswered: Bool = made.reply?.answered ?? false
            check(madeKind == VegapunkCardKind.note && made.actions.isEmpty && isAnswered,
                  "a question answered \(what) is a note, with nothing to press: \(madeKind)", &ok)
            check(made.headline == VegapunkReplyCards.askHeadline && madeClosing == VegapunkReplyCards.answeredClosing,
                  "and says it was answered: \(madeClosing)", &ok)
        }
        check(VegapunkReplyCards.answeredNoteIDs(in: answered) == [askID]
                && VegapunkReplyCards.answeredNoteIDs(in: receipts).isEmpty,
              "an answer note in the receipts names the note it answers", &ok)
        let forged = decoded(answeredReceiptsJSON(requestID: VegapunkNoteRequest.answerPrefix + "../x:1"))
        check(forged.map { VegapunkReplyCards.answeredNoteIDs(in: $0).isEmpty } == true,
              "a request id naming no note answers nothing", &ok)
        check(VegapunkReplyCards.card(noteID: "1797700300-thr", receipts: receipts, answered: [], clock: clock,
                                      day: day) == nil
                && VegapunkReplyCards.card(noteID: "1797999999-none", receipts: receipts, answered: [], clock: clock,
                                           day: day) == nil
                && VegapunkReplyCards.card(noteID: answerNoteID, receipts: answered, answered: [], clock: clock,
                                           day: day) == nil,
              "a reply in a card's thread stays in its thread, and a note with no reply has no card", &ok)
        let cut: String = VegapunkReplyCards.quote(String(repeating: "w ", count: 400)) ?? ""
        check(cut.count == VegapunkReplyCards.maximumQuote && cut.hasSuffix("\u{2026}"),
              "the quote is cut at \(VegapunkReplyCards.maximumQuote): \(cut.count)", &ok)
        let joined: String = VegapunkReplyCards.quote("a\n\n b") ?? ""
        check(VegapunkReplyCards.quote(" \n ") == nil && joined == "a b", "and is one line: \(joined)", &ok)

        // A reply opens by itself once: the newest, never a thread's.
        let first = VegapunkReplyCards.offer(receipts, seenCursor: "", offeredCursor: "", settled: [])
        check(first.noteID == askID && first.cursor == "000000000022",
              "the newest new reply outside a thread opens by itself: \(first)", &ok)
        let again = VegapunkReplyCards.offer(receipts, seenCursor: "", offeredCursor: first.cursor, settled: [])
        check(again.noteID == nil && again.cursor == first.cursor, "once", &ok)
        let seen = VegapunkReplyCards.offer(receipts, seenCursor: "000000000022", offeredCursor: "", settled: [])
        check(seen.noteID == nil && seen.cursor == "000000000022",
              "a reply seen on an earlier visit does not, and is passed over", &ok)
        let done = VegapunkReplyCards.offer(receipts, seenCursor: "", offeredCursor: "", settled: [askID])
        let doneThere = VegapunkReplyCards.offer(answered, seenCursor: "", offeredCursor: "", settled: [])
        check(done.noteID == nil && done.cursor == "000000000022" && doneThere.noteID == nil,
              "nor one already answered or acknowledged", &ok)
        let none = VegapunkReplyCards.offer(nil, seenCursor: "", offeredCursor: "000000000007", settled: [])
        check(none.noteID == nil && none.cursor == "000000000007", "no receipts offer nothing, and keep the cursor", &ok)
    }

    private static func checkTheReplyRounds(_ ok: inout Bool) {
        print("\n-- a reply's round in the box --")
        guard let receipts = decoded(replyReceiptsJSON), let answered = decoded(answeredReceiptsJSON()) else {
            fail("the reply fixtures should decode", &ok)
            return
        }
        let at = instant("2026-12-19T10:30:00Z")
        // The session started before every reply in the fixture.
        let start = "000000000020"
        let rounds = VegapunkLineModel.rounds(.read(receipts, at: at), sent: [], seenCursor: start,
                                              sessionCursor: start, limit: 10)
        guard let ask = rounds.first(where: { $0.id == askID }), let tell = rounds.first(where: { $0.id == tellID }) else {
            fail("both replied notes should be rounds: \(rounds.map(\.id))", &ok)
            return
        }
        check(ask.opensCard && ask.replyAsks, "a question's round opens as a card, and asks", &ok)
        check(tell.opensCard && !tell.replyAsks && !rounds.contains { $0.id == "1797700300-thr" },
              "a note's round opens as a card and asks nothing, and a thread's stays out: \(rounds.map(\.id))", &ok)
        let askHeader: String = VegapunkRoundView.cardReplyHeader(ask, at: nil)
        let tellHeader: String = VegapunkRoundView.cardReplyHeader(tell, at: nil)
        check(askHeader == "The first mate asks you" && tellHeader == "The first mate replied",
              "and says which: \(askHeader), \(tellHeader)", &ok)
        check(VegapunkRoundView.offersCard(ask) && VegapunkRoundView.offersCard(tell),
              "with a button to open it", &ok)

        // An earlier session's replies are history: nothing of them stays.
        let later = VegapunkLineModel.rounds(.read(receipts, at: at), sent: [], seenCursor: "000000000023",
                                             sessionCursor: "000000000023", limit: 10)
        check(later.isEmpty, "a launch after them keeps none of them: \(later.map(\.id))", &ok)

        // Answered in the receipts: the question goes, and the answer waits
        // on the first mate in the captain's own words.
        let after = VegapunkLineModel.rounds(.read(answered, at: at), sent: [], seenCursor: start, sessionCursor: start,
                                             limit: 10)
        guard let answer = after.first(where: { $0.id == answerNoteID }) else {
            fail("the answer should be a round: \(after.map(\.id))", &ok)
            return
        }
        check(!after.contains { $0.id == askID } && after.contains { $0.id == tellID },
              "a question answered leaves the box, and the other reply stays: \(after.map(\.id))", &ok)
        let answerHeader: String = VegapunkRoundView.askHeader(answer)
        let expectedHeader = "You answered the first mate \u{00B7} " + WorkspaceSignals.clock(at)
        check(answer.isAnswerToReply && !answer.opensCard && answer.words == answerWords,
              "the answer's round is the captain's own words, not the line naming the note: \(answer.words)", &ok)
        check(answerHeader == expectedHeader, "and says whom it answers: \(answerHeader)", &ok)

        // Answered this session, before the receipts list it.
        let sent = VegapunkSentNote(requestID: VegapunkNoteRequest.answer(to: askID), words: answerWords, taskID: nil,
                                    at: instant("2026-12-19T10:40:00Z"), noteID: nil, notWoken: false,
                                    body: VegapunkNoteBody.answer(noteID: askID, reply: askReply, words: answerWords))
        let session = VegapunkLineModel.rounds(.read(receipts, at: at), sent: [sent], seenCursor: start,
                                               sessionCursor: start, settled: [askID], limit: 10)
        guard let newest = session.last else {
            fail("the answer just sent should be a round", &ok)
            return
        }
        let waiting: Bool = newest.reply == VegapunkRound.Reply.waiting
        check(!session.contains { $0.id == askID } && newest.words == answerWords && newest.isAnswerToReply && waiting,
              "an answer just sent joins the box at once, and its question leaves it", &ok)
    }

    private static func checkTheThread(_ ok: inout Bool) {
        print("\n-- a card's thread --")
        guard let receipts = receipts() else {
            fail("the fixture should decode", &ok)
            return
        }
        let reading = VegapunkInboxReading.read(receipts, at: Date())
        let thread = VegapunkLineModel.thread(for: taskID, reading, sent: [], seenCursor: "")
        check(thread.map(\.id) == ["1797600300-thr"] && thread.first?.words == "Why warm and not cool?"
                && thread.first?.taskID == taskID && thread.first?.reply == .waiting && thread.first?.isWaiting == true,
              "the card's note, its first line left to firstmate: \(thread)", &ok)
        check(VegapunkLineModel.thread(for: "grandline-other", reading, sent: [], seenCursor: "").isEmpty,
              "another card's thread is its own", &ok)
        let sent = VegapunkSentNote(requestID: "grandline:vegapunk:thread:new", words: "and the lighthouse?",
                                    taskID: taskID, at: Date(), noteID: nil, notWoken: true)
        let grown = VegapunkLineModel.thread(for: taskID, reading, sent: [sent], seenCursor: "")
        check(grown.map(\.words) == ["Why warm and not cool?", "and the lighthouse?"] && grown.last?.reply == .notWoken,
              "a reply just sent joins the end, saved but not woken: \(grown.map(\.reply))", &ok)
        check(VegapunkLineModel.rounds(reading, sent: [sent], seenCursor: "", sessionCursor: "", limit: 10)
                .allSatisfy { $0.words != "and the lighthouse?" },
              "and stays out of the box's rounds", &ok)
    }

    private static func checkTheFirstMate(_ ok: inout Bool) {
        print("\n-- the island's first mate --")
        guard let receipts = receipts() else {
            fail("the fixture should decode", &ok)
            return
        }
        let read = VegapunkInboxReading.read(receipts, at: Date())
        check(VegapunkLineModel.firstMate(read, sent: [], recording: true) == .listening, "recording is listening", &ok)
        check(VegapunkLineModel.firstMate(read, sent: [], recording: false) == .working,
              "a pending note with no reply is working", &ok)
        let quiet = VegapunkInboxReceipts(pending: [], handled: receipts.handled, replies: [], replyCursor: "", omitted: [])
        check(VegapunkLineModel.firstMate(.read(quiet, at: Date()), sent: [], recording: false) == .idle,
              "nothing waiting is idle", &ok)
        let sent = VegapunkSentNote(requestID: "grandline:vegapunk:line:x", words: "hi", taskID: nil, at: Date(),
                                    noteID: nil, notWoken: false)
        check(VegapunkLineModel.firstMate(.read(quiet, at: Date()), sent: [sent], recording: false) == .working,
              "a note just sent is working before the receipts list it", &ok)
        let failed = VegapunkInboxReading.failed(.notJSON, at: Date(), last: quiet)
        let states: [VegapunkInboxReading] = [.notRead, .reading, .noHome(path: "/x"), failed]
        check(states.allSatisfy { VegapunkLineModel.firstMate($0, sent: [], recording: false) == .notKnown },
              "not read, no home and a failed read are not known, never idle", &ok)
        check(VegapunkLineModel.firstMate(.noInbox(path: "/x"), sent: [], recording: false) == .idle,
              "a home with no inbox script has no notes to wait on: idle, as a fact", &ok)
        let words = VegapunkSceneModel.islandLabel(lights: .count(0), firstMate: .notKnown)
        check(words.contains("not known") && !words.contains("is idle"), "and the island says so: \(words)", &ok)
        check(VegapunkSea.FirstMate.notKnown.words == "not known", "in words", &ok)
    }

    // MARK: 9 - dictation in the box

    /// The engine, as the box sees it. A start that finds a permission
    /// missing ends the recording inside the call, as the real one does.
    final class FakeBoxEngine: DictationBoxEngine {
        var isBusy = false
        var targets: [DictationDeliveryTarget] = []
        var stops = 0
        var endsAtStart: DictationStatus?

        func startRecording(deliveringTo target: DictationDeliveryTarget) {
            targets.append(target)
            if let endsAtStart { target.dictationEnded(endsAtStart) }
        }

        func stopRecording() { stops += 1 }
    }

    final class FakeClock {
        var now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    }

    /// The box's dictation, with what it put in and how it ended.
    final class BoxDictation {
        let engine = FakeBoxEngine()
        let clock = FakeClock()
        let dictation: VegapunkLineDictation
        var words: [String] = []
        var ended: [DictationStatus] = []

        init(timing: VegapunkLineDictation.Timing = VegapunkLineDictation.standardTiming) {
            let engine = self.engine, clock = self.clock
            dictation = VegapunkLineDictation(engine: { engine }, timing: timing, clock: { clock.now })
            dictation.onWords = { [unowned self] in self.words.append($0) }
            dictation.onEnded = { [unowned self] in self.ended.append($0) }
        }

        func at(_ seconds: TimeInterval, since start: Date) {
            clock.now = start.addingTimeInterval(seconds)
        }
    }

    private static func checkBoxDictation(_ ok: inout Bool) {
        let box = BoxDictation()
        let dictation = box.dictation
        let start = box.clock.now
        check(dictation.toggle() == nil && dictation.isRecording && box.engine.targets.count == 1
                && dictation.state == .listening(since: start),
              "a press starts the box's own recording", &ok)
        check(box.engine.targets.first === dictation,
              "the engine's words go to the box, not to a paste", &ok)
        check(dictation.words == "Listening\u{2026}" && dictation.debugIsTimerRunning,
              "the box says it is listening, and looks for a pause", &ok)
        dictation.dictationHeard("pick the blue hour")
        check(dictation.words == "Listening: \u{2026}pick the blue hour",
              "the line under the box shows what is heard: \(dictation.words ?? "nil")", &ok)
        check(dictation.toggle() == nil && dictation.state == .finishing && box.engine.stops == 1
                && !dictation.debugIsTimerRunning && dictation.debugIsWaiting,
              "a second press stops it and waits for the words", &ok)
        check(dictation.words == "Writing down what you said\u{2026}", "the box says the words are coming", &ok)
        check(dictation.toggle() == nil && box.engine.stops == 1 && box.engine.targets.count == 1,
              "a press while the words are on their way starts and stops nothing", &ok)
        dictation.dictationHeard("a late partial")
        check(dictation.heard == "pick the blue hour", "a partial after the stop is not shown", &ok)
        dictation.dictationDelivered("  pick the blue hour  ")
        check(box.words == ["pick the blue hour"] && dictation.state == .idle && dictation.pieces == 1
                && !dictation.debugIsWaiting && dictation.words == nil,
              "the words go in once, trimmed, and the box is quiet again", &ok)
        check(box.engine.targets.count == 1 && box.ended.isEmpty,
              "a stop the captain made starts no next piece and reports no ending", &ok)
        dictation.stop()
        check(box.engine.stops == 1, "a stop with nothing recording asks the engine for nothing", &ok)
    }

    private static func checkWhatDictationRefuses(_ ok: inout Bool) {
        let box = BoxDictation()
        AppLockGate.shared.setLocked(true)
        check(box.dictation.toggle() == .locked && box.engine.targets.isEmpty && !box.dictation.isRecording,
              "a locked app records nothing (GL-09)", &ok)
        AppLockGate.shared.setLocked(false)
        box.engine.isBusy = true
        check(box.dictation.toggle() == .busy && box.engine.targets.isEmpty,
              "a recording already running is never started over", &ok)
        box.engine.isBusy = false
        let missing = VegapunkLineDictation(engine: { nil })
        check(missing.toggle() == .unavailable && !missing.isRecording, "no engine yet is said, not ignored", &ok)
        for refusal in [VegapunkLineDictation.Refusal.locked, .busy, .unavailable] {
            check(!refusal.message.isEmpty, "the refusal \(refusal) has words", &ok)
        }
        // A permission the start finds missing ends it at once, with its
        // own words.
        box.engine.endsAtStart = .needsMicrophone
        check(box.dictation.toggle() == nil && box.dictation.state == .idle && box.ended == [.needsMicrophone]
                && !box.dictation.debugIsTimerRunning,
              "a missing microphone ends the recording at its start: \(box.ended)", &ok)
        check(VegapunkLineDictation.endedWords(.needsMicrophone)?.contains("microphone") == true
                && VegapunkLineDictation.endedWords(.didNotCatchThat)?.contains("catch") == true
                && VegapunkLineDictation.endedWords(.ready)?.contains("Nothing was written down") == true,
              "an ending with no words says why (GL-14)", &ok)
        check(VegapunkLineDictation.endedWords(.recording) == nil
                && VegapunkLineDictation.endedWords(.transcribing) == nil,
              "a status mid-recording is not an ending", &ok)
        // The engine ends a piece it dropped: the box is quiet again.
        box.engine.endsAtStart = nil
        _ = box.dictation.toggle()
        box.dictation.dictationEnded(.didNotCatchThat)
        check(box.dictation.state == .idle && box.ended.last == .didNotCatchThat
                && !box.dictation.debugIsTimerRunning && box.words.isEmpty,
              "a recording the engine ended leaves the box idle and puts nothing in", &ok)
    }

    private static func checkDictationInPieces(_ ok: inout Bool) {
        let box = BoxDictation()
        let dictation = box.dictation
        let start = box.clock.now
        _ = dictation.toggle()
        box.at(50, since: start)
        dictation.dictationHeard("the plan has three parts")
        box.at(99.5, since: start)
        dictation.tick()
        check(dictation.state.isListening && box.engine.stops == 0,
              "a piece is never cut before its length, however quiet", &ok)
        box.at(100.2, since: start)
        dictation.dictationHeard("the plan has three parts first")
        box.at(101.2, since: start)
        dictation.tick()
        check(dictation.state.isListening && box.engine.stops == 0, "a piece past its length waits for a pause", &ok)
        box.at(101.8, since: start)
        dictation.tick()
        check(dictation.state == .writingDown && box.engine.stops == 1 && !dictation.debugIsTimerRunning,
              "a pause past the piece's length cuts it", &ok)
        check(dictation.words?.contains("next part") == true, "the box says the next part follows", &ok)
        dictation.dictationHeard("words from nowhere")
        check(dictation.heard == "the plan has three parts first", "nothing is heard between pieces", &ok)
        box.at(102.3, since: start)
        let second = box.clock.now
        dictation.dictationDelivered("the plan has three parts first")
        check(box.words == ["the plan has three parts first"] && box.engine.targets.count == 2
                && dictation.state == .listening(since: second) && dictation.heard.isEmpty,
              "the piece's words go in and the next piece starts as they land", &ok)
        // The second piece talks without a pause, so the ceiling cuts it.
        box.at(159.9, since: second)
        dictation.dictationHeard("second part with no pause at all")
        dictation.tick()
        check(dictation.state.isListening, "a piece talking without a pause runs to its ceiling", &ok)
        box.at(160, since: second)
        dictation.dictationHeard("second part with no pause at all still")
        dictation.tick()
        check(dictation.state == .writingDown && box.engine.stops == 2, "the ceiling cuts a piece with no pause", &ok)
        // The captain stops while the cut piece is on its way.
        check(dictation.toggle() == nil && dictation.state == .finishing && box.engine.stops == 2,
              "a stop between pieces asks the engine for nothing more", &ok)
        dictation.dictationDelivered("second part with no pause at all still")
        check(box.words.count == 2 && dictation.pieces == 2 && dictation.state == .idle
                && box.engine.targets.count == 2,
              "the last piece goes in and no third piece starts", &ok)
        // A lock between pieces: the words go in, and nothing records.
        _ = dictation.toggle()
        let third = box.clock.now
        box.at(102, since: third)
        dictation.tick()
        check(dictation.state == .writingDown, "fixture: the third piece is cut", &ok)
        AppLockGate.shared.setLocked(true)
        dictation.dictationDelivered("said before the lock")
        AppLockGate.shared.setLocked(false)
        check(box.words.last == "said before the lock" && dictation.state == .idle && box.engine.targets.count == 3,
              "a lock between pieces keeps the words and starts no next piece", &ok)
        // A recording elsewhere between pieces: no next piece over it.
        _ = dictation.toggle()
        let fourth = box.clock.now
        box.at(102, since: fourth)
        dictation.tick()
        box.engine.isBusy = true
        dictation.dictationDelivered("before the other recording")
        box.engine.isBusy = false
        check(dictation.state == .idle && box.engine.targets.count == 4,
              "a busy engine between pieces ends the box's recording", &ok)
    }

    private static func checkTheWaitForWords(_ ok: inout Bool) {
        var timing = VegapunkLineDictation.standardTiming
        timing.deliveryWait = 0.05
        let box = BoxDictation(timing: timing)
        _ = box.dictation.toggle()
        box.dictation.dictationHeard("words that are slow to land")
        _ = box.dictation.toggle()
        check(box.dictation.state == .finishing && box.dictation.debugIsWaiting, "fixture: the box waits", &ok)
        VegapunkSnapshotSelfTest.spin { box.dictation.state == .idle }
        check(box.dictation.state == .idle && box.dictation.words == nil,
              "the box stops saying it is writing down after its wait", &ok)
        box.dictation.dictationDelivered("words that are slow to land")
        check(box.words == ["words that are slow to land"] && box.dictation.state == .idle,
              "words that land after the wait still go in", &ok)
        check(VegapunkLineDictation.tail(of: String(repeating: "a", count: 50) + " the end", limit: 20)
                == String(repeating: "a", count: 12) + " the end",
              "the line under the box shows the last words heard", &ok)
    }

    private static func checkWhereAPieceIsCut(_ ok: inout Bool) {
        let timing = VegapunkLineDictation.standardTiming
        let table: [(elapsed: TimeInterval, quiet: TimeInterval, cut: Bool)] = [
            (99.9, 60, false),
            (100, 1.4, false),
            (100, 1.5, true),
            (129.9, 1.4, false),
            (129.9, 1.5, true),
            (130, 0.5, false),
            (130, 0.6, true),
            (159.9, 0, false),
            (160, 0, true),
        ]
        for row in table {
            check(VegapunkLineDictation.shouldCut(elapsed: row.elapsed, quiet: row.quiet, timing: timing) == row.cut,
                  "a piece \(row.elapsed)s long, quiet for \(row.quiet)s, is cut: \(row.cut)", &ok)
        }
        check(timing.pieceLength == 100 && timing.pause == 1.5 && timing.pieceCeiling == 160,
              "the pieces are about 100 seconds, cut at a 1.5 second pause, never past 160 (V10)", &ok)
    }

    // MARK: 10 - the Dictation key

    final class FakeKeyTarget: DictationKeyTarget {
        var takesDictationKey = false
        var presses = 0
        func dictationKeyPressed() { presses += 1 }
    }

    private static func checkTheDictationKey(_ ok: inout Bool) {
        let box = FakeKeyTarget()
        DictationKeyRouting.register(box)
        DictationKeyRouting.register(box)
        check(DictationKeyRouting.focusedTarget() !== box, "a box without the focus does not take the key", &ok)
        box.takesDictationKey = true
        check(DictationKeyRouting.focusedTarget() === box, "a box with the focus takes the key", &ok)
        DictationKeyRouting.unregister(box)
        check(DictationKeyRouting.focusedTarget() !== box,
              "unregister takes a box off the route, however often it was registered", &ok)
        weak var gone: FakeKeyTarget?
        do {
            let short = FakeKeyTarget()
            short.takesDictationKey = true
            DictationKeyRouting.register(short)
            gone = short
            check(DictationKeyRouting.focusedTarget() === short, "fixture: the short-lived box takes the key", &ok)
        }
        check(gone == nil && DictationKeyRouting.focusedTarget() == nil,
              "the route holds a box weakly, so a box that is gone takes nothing", &ok)
    }

    // MARK: 11 - the page's send rules

    private static func checkTheDraftKeepsTheRequestID(_ ok: inout Bool) {
        let legacy = Data(#"{"picks": {}, "reply": "kept words", "question": "", "updated": 0}"#.utf8)
        let decoded = try? JSONDecoder().decode(VegapunkDraft.self, from: legacy)
        check(decoded?.reply == "kept words" && decoded?.requestID == "",
              "a draft written before Phase 3 still reads, with no request id (GL-01)", &ok)
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fm-vegapunk-line-drafts-\(UUID().uuidString)", isDirectory: true)
        defer { VegapunkSnapshotSelfTest.remove(folder) }
        let store = VegapunkDraftStore(directory: folder)
        store.save(VegapunkDraft(reply: "hello", requestID: lineID), for: VegapunkController.lineDraftKey)
        let relaunched = VegapunkDraftStore(directory: folder)
        check(relaunched.draft(for: VegapunkController.lineDraftKey, question: "")?.requestID == lineID,
              "the box's words keep their request id across a relaunch", &ok)
        let other = VegapunkNoteRequest.line()
        relaunched.save(VegapunkDraft(reply: "hello", requestID: other), for: VegapunkController.lineDraftKey)
        check(VegapunkDraftStore(directory: folder).draft(for: VegapunkController.lineDraftKey, question: "")?
                .requestID == other,
              "a new request id for the same words is kept, not taken for no change", &ok)
        check(VegapunkController.lineDraftKey == "line:box" && VegapunkController.threadDraftKey(taskID)
                == "thread:\(taskID)",
              "the box and each thread keep their drafts apart from the cards'", &ok)
    }

    private static func checkTheSendRules(_ ok: inout Bool) {
        var kept: VegapunkController.KeptRequest?
        var minted = 0
        let mint = { () -> String in
            minted += 1
            return VegapunkNoteRequest.linePrefix + "id-\(minted)"
        }
        let first = VegapunkController.requestID(for: "hello", kept: &kept, mint: mint)
        let retried = VegapunkController.requestID(for: "hello", kept: &kept, mint: mint)
        check(first == retried && minted == 1, "the same words sent again keep their request id: one note", &ok)
        let changed = VegapunkController.requestID(for: "hello there", kept: &kept, mint: mint)
        check(changed != first && minted == 2 && kept?.words == "hello there",
              "changed words are a new note with a new request id", &ok)
        check(VegapunkController.keptID(kept, for: "hello there") == changed
                && VegapunkController.keptID(kept, for: "something else").isEmpty,
              "a draft keeps the request id only for the words it was sent with", &ok)

        let note = VegapunkNote.thread("is B still open?", taskID: taskID, headline: "Pick A or B",
                                       requestID: threadID)
        let receipt = VegapunkNoteReceipt(outcome: "created", id: "1797600500-new", requestID: threadID,
                                          saved: true, announced: true, acknowledged: false)
        let sent = VegapunkController.savedNote(note, outcome: .sent(receipt))
        check(sent?.noteID == "1797600500-new" && sent?.notWoken == false && sent?.taskID == taskID
                && sent?.body == note.body && sent?.words == "is B still open?",
              "a sent note is kept with its exact body, to wake again under the same id", &ok)
        check(VegapunkController.savedNote(note, outcome: .notWoken(nil))?.notWoken == true,
              "a note saved but not woken is kept, and marked", &ok)
        let lost: [VegapunkActions.NoteOutcome] = [.refused(.locked), .failed(message: "no"),
                                                   .unknown(message: "timed out")]
        check(lost.allSatisfy { VegapunkController.savedNote(note, outcome: $0) == nil },
              "a refused, failed or unknown send keeps nothing: the words stay in the box", &ok)

        let replay = VegapunkNoteReceipt(outcome: "replay", id: "1797600500-new", requestID: threadID,
                                         saved: true, announced: true, acknowledged: false)
        check(VegapunkController.status(for: .sent(nil)) == .done("Sent. The first mate has your note.")
                && VegapunkController.status(for: .sent(replay)) == .done("firstmate already had this note."),
              "a send says it was sent, and a replay says firstmate already had it", &ok)
        check(VegapunkController.status(for: .notWoken(nil)).text.contains("Wake again"),
              "saved but not woken says how to wake it (GL-14)", &ok)
        check(VegapunkController.status(for: .refused(.locked)) == .refused(VegapunkActions.NoteRefusal.locked.message)
                && VegapunkController.status(for: .failed(message: "it said no")) == .failed("it said no")
                && VegapunkController.status(for: .unknown(message: "timed out")) == .unknown("timed out"),
              "a refusal, a failure and an unknown are each said in their own words", &ok)

        check(VegapunkController.lineNotice(.noInbox(path: "/x/bin/fm-inbox.sh"))?.contains("fm-inbox.sh") == true,
              "a home with no inbox script says so under the box", &ok)
        let failed = VegapunkController.lineNotice(.failed(.notJSON, at: Date(), last: nil))
        check(failed?.hasPrefix("Couldn\u{2019}t read the first mate\u{2019}s replies") == true,
              "a failed read of the replies is said under the box: \(failed ?? "nil")", &ok)
        let quiet = VegapunkInboxReceipts()
        check(VegapunkController.lineNotice(.read(quiet, at: Date())) == nil
                && VegapunkController.lineNotice(.notRead) == nil,
              "a readable inbox needs no notice", &ok)
    }

}

#endif
