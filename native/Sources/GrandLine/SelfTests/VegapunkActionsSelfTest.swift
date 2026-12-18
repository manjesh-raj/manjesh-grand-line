// Grand Line - native macOS app.
//
// Vegapunk, Phase 1: a card's writes, headless
// (`FM_RUN_VEGAPUNK_ACTIONS_TESTS`). No case runs a real firstmate script:
// every write goes to a fake runner, or to a stub `fm-captain-hold.sh` in a
// scratch home under the temporary folder (the only place
// `ExternalToolGuard` lets a suite run an `fm-*.sh`).
//
// What it pins:
//
//  1. **The argv**: answer (close), answer (release) and put aside, and the
//     command box showing what runs, with the file's path and a long reason
//     by name.
//  2. **What is refused before anything is written**: a task id that is not
//     a slug or reads as a flag, an empty answer, only a letter, over 8192
//     bytes, no reason, and a day that is not after today.
//  3. **The two gates**: a locked app and the setting off each refuse with
//     nothing run and no answer file written, the lock first. The read is
//     gated by neither.
//  4. **The answer file**: exactly the words, mode 0600, in the folder it
//     was given, and removed once the run is over, whatever it said. A file
//     that cannot be written refuses the send.
//  5. **Outcomes (GL-14)**: only exit 0 is done. The script's refusal is
//     shown as printed. A timeout is unknown, never done. One write per call
//     at a time.
//  6. **A real run** through `Subprocess`, against the stub, which records
//     its argv, the file's contents and the file's mode.
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import Foundation

enum VegapunkActionsSelfTest {

    static func run() -> Bool {
        let wasLocked = AppLockGate.shared.isLocked
        let wasOn = AppSettings.shared.vegapunkAnswersCalls
        defer {
            AppLockGate.shared.setLocked(wasLocked)
            AppSettings.shared.vegapunkAnswersCalls = wasOn
        }
        var ok = true
        for each in [checkTheArgv, checkTheCommandBox, checkWhatIsRefused, checkTheGates, checkTheAnswerFile,
                     checkAnUnwritableAnswerFile, checkTheOutcomes, checkOneWriteACall, checkTheRead,
                     checkARealRun] {
            AppLockGate.shared.setLocked(false)
            AppSettings.shared.vegapunkAnswersCalls = true
            var caseOK = true
            each(&caseOK)
            ok = ok && caseOK
        }
        print(ok ? "VegapunkActionsSelfTest: all checks passed" : "VegapunkActionsSelfTest: FAILED")
        return ok
    }

    private static let taskID = "grandline-palette-call"
    private static let words = "Which palette? (b) go warm\n\nand keep the lighthouse"

    /// Local noon on a fixed day, so no runner's time zone moves "tomorrow"
    /// (AGENTS.md, "Writing a self-test").
    private static let today: Date = {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 12)) ?? Date()
    }()

    // MARK: Fixtures

    /// The stub script. It records what it was given in the home's `state/`
    /// folder, then answers as the real one does, or refuses as it does
    /// while the captain is away when `state/away` exists.
    static let stubScript = """
        #!/bin/bash
        printf '%s\\n' "$@" > "$FM_HOME/state/argv.txt"
        case "$1" in
          answer)
            cat "$4" > "$FM_HOME/state/answer-copy.txt"
            stat -f %Lp "$4" > "$FM_HOME/state/answer-mode.txt"
            if [ "$5" = "--release" ] && [ -e "$FM_HOME/state/away" ]; then
              printf 'fm-captain-hold: task %s stays held: the away-posture record exists\\n' "$2" >&2
              exit 1
            fi
            [ "$5" = "--release" ] && echo "released: $2" || echo "answered: $2"
            ;;
          hold) echo "$2" ;;
          *) echo "fm-captain-hold: usage" >&2; exit 2 ;;
        esac
        """

    private static func makeHome() -> URL {
        let home = VegapunkSnapshotSelfTest.makeHome(script: nil)
        let script = home.appendingPathComponent(VegapunkActions.holdScriptPath)
        try? Data(stubScript.utf8).write(to: script)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return home
    }

    private static func scratchFolder() -> URL {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fm-vegapunk-answers-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func files(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    private static func mode(_ path: String) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber)?.intValue
    }

    private static func makeActions(home: URL, runner: VegapunkSnapshotSelfTest.HeldRunner, folder: URL) -> VegapunkActions {
        let day = today
        return VegapunkActions(home: { home }, runner: runner.run, temporaryDirectory: folder, today: { day })
    }

    /// Runs `write` and waits for its one callback.
    private static func perform(_ actions: VegapunkActions, _ write: VegapunkWrite,
                                timeout: TimeInterval = 5) -> [VegapunkActions.Outcome] {
        var outcomes: [VegapunkActions.Outcome] = []
        actions.perform(write) { outcomes.append($0) }
        VegapunkSnapshotSelfTest.spin(timeout: timeout) { !outcomes.isEmpty }
        // Long enough for a second callback to show, if one ever came.
        VegapunkSnapshotSelfTest.spin(for: 0.05)
        return outcomes
    }

    // MARK: 1 - the argv

    private static func checkTheArgv(_ ok: inout Bool) {
        print("\n-- the argv --")
        let close = VegapunkWrite.answer(taskID: taskID, words: words, release: false)
        let release = VegapunkWrite.answer(taskID: taskID, words: words, release: true)
        let aside = VegapunkWrite.putAside(taskID: taskID, reason: "Pick A or B", until: "2026-12-18")
        check(close.arguments(decisionFile: "/x/a.txt") == ["answer", taskID, "--decision-file", "/x/a.txt"],
              "answer, closing the call: \(close.arguments(decisionFile: "/x/a.txt"))", &ok)
        check(release.arguments(decisionFile: "/x/a.txt")
                == ["answer", taskID, "--decision-file", "/x/a.txt", "--release"],
              "answer, releasing the held work", &ok)
        check(aside.arguments(decisionFile: "unused")
                == ["hold", taskID, "--reason", "Pick A or B", "--until", "2026-12-18"],
              "put aside: a dated hold with the call's own reason", &ok)
        check(close.taskID == taskID && aside.taskID == taskID, "each write knows its task", &ok)
    }

    private static func checkTheCommandBox(_ ok: inout Bool) {
        print("\n-- the command box shows what runs --")
        let close = VegapunkWrite.answer(taskID: taskID, words: words, release: false)
        check(VegapunkActions.displayCommand(close)
                == "fm-captain-hold.sh answer grandline-palette-call --decision-file <your answer>",
              "close: \(VegapunkActions.displayCommand(close))", &ok)
        let release = VegapunkWrite.answer(taskID: taskID, words: words, release: true)
        check(VegapunkActions.displayCommand(release).hasSuffix("--decision-file <your answer> --release"),
              "release: \(VegapunkActions.displayCommand(release))", &ok)
        let aside = VegapunkWrite.putAside(taskID: taskID, reason: "don't ship yet", until: "2026-12-18")
        check(VegapunkActions.displayCommand(aside)
                == "fm-captain-hold.sh hold grandline-palette-call --reason 'don'\\''t ship yet' --until 2026-12-18",
              "a short reason, quoted as a shell would take it: \(VegapunkActions.displayCommand(aside))", &ok)
        let long = VegapunkWrite.putAside(taskID: taskID, reason: String(repeating: "a long reason ", count: 6),
                                          until: "2026-12-18")
        let multi = VegapunkWrite.putAside(taskID: taskID, reason: "two\nlines", until: "2026-12-18")
        for write in [long, multi] {
            check(VegapunkActions.displayCommand(write)
                    == "fm-captain-hold.sh hold grandline-palette-call --reason \(VegapunkActions.reasonPlaceholder) "
                        + "--until 2026-12-18",
                  "a long or multi-line reason is shown by name: \(VegapunkActions.displayCommand(write))", &ok)
        }
        check(VegapunkActions.displayRead(taskID: taskID) == "fm-crew-state.sh grandline-palette-call",
              "the read", &ok)
    }

    // MARK: 2 - refused before anything is written

    private static func checkWhatIsRefused(_ ok: inout Bool) {
        print("\n-- refused before anything is written --")
        func refusal(_ write: VegapunkWrite) -> VegapunkActions.Refusal? {
            VegapunkActions.validate(write, today: today)
        }
        for id in ["", "-rf", "--release", "../outside", "a b", "a/b", ".hidden", "x;y"] {
            check(refusal(.answer(taskID: id, words: words, release: false)) == .badTaskID(id),
                  "\"\(id)\" is not a task id firstmate takes", &ok)
        }
        check(refusal(.answer(taskID: taskID, words: " \n ", release: false)) == .answer(.needsWords),
              "an empty answer", &ok)
        check(refusal(.answer(taskID: taskID, words: "(b)", release: false)) == .answer(.onlyALetter),
              "only a letter", &ok)
        let long = String(repeating: "\u{20AC}", count: 3000)
        check(refusal(.answer(taskID: taskID, words: long, release: false)) == .answer(.tooLong(bytes: 9000)),
              "over 8192 bytes", &ok)
        check(refusal(.answer(taskID: taskID, words: words, release: true)) == nil, "a real answer passes", &ok)
        check(refusal(.putAside(taskID: taskID, reason: "  ", until: "2026-12-18")) == .emptyReason, "no reason", &ok)
        for day in ["2026-12-17", "2026-12-16", "2026-02-30", "2026-12-1", "tomorrow", ""] {
            check(refusal(.putAside(taskID: taskID, reason: "Pick A or B", until: day)) == .badDate(day),
                  "\"\(day)\" is not a day after today", &ok)
        }
        for day in ["2026-12-18", "2027-06-01"] {
            check(refusal(.putAside(taskID: taskID, reason: "Pick A or B", until: day)) == nil, "\(day) passes", &ok)
        }
        check(VegapunkActions.dayString(VegapunkActions.tomorrow(after: today)) == "2026-12-18",
              "Put aside offers tomorrow", &ok)
    }

    // MARK: 3 - the gates

    private static func checkTheGates(_ ok: inout Bool) {
        print("\n-- a locked app, and the setting off, refuse with nothing run --")
        let home = makeHome()
        let folder = scratchFolder()
        defer {
            VegapunkSnapshotSelfTest.remove(home)
            VegapunkSnapshotSelfTest.remove(folder)
        }
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        let actions = makeActions(home: home, runner: runner, folder: folder)
        let writes: [VegapunkWrite] = [.answer(taskID: taskID, words: words, release: false),
                                       .putAside(taskID: taskID, reason: "Pick A or B", until: "2026-12-18")]
        AppLockGate.shared.setLocked(true)
        for write in writes {
            check(perform(actions, write) == [.refused(.locked)], "locked: \(write.arguments(decisionFile: "f")[0])", &ok)
        }
        AppLockGate.shared.setLocked(false)
        AppSettings.shared.vegapunkAnswersCalls = false
        for write in writes {
            check(perform(actions, write) == [.refused(.answeringOff)],
                  "the setting off: \(write.arguments(decisionFile: "f")[0])", &ok)
        }
        AppLockGate.shared.setLocked(true)
        check(perform(actions, writes[0]) == [.refused(.locked)], "both closed: the lock is said first", &ok)
        check(runner.invocations.isEmpty && files(in: folder).isEmpty,
              "nothing ran and no answer file was written: \(runner.invocations.count), \(files(in: folder))", &ok)

        // Discriminating: the same write with both gates open does run.
        AppLockGate.shared.setLocked(false)
        AppSettings.shared.vegapunkAnswersCalls = true
        var outcome: VegapunkActions.Outcome?
        actions.perform(writes[0]) { outcome = $0 }
        check(runner.invocations.count == 1 && outcome == nil, "with both open, the same write runs", &ok)
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited("answered: \(taskID)"))
        VegapunkSnapshotSelfTest.spin { outcome != nil }
    }

    // MARK: 4 - the answer file

    private static func checkTheAnswerFile(_ ok: inout Bool) {
        print("\n-- the answer file: the words, 0600, removed after --")
        let home = makeHome()
        let folder = scratchFolder()
        defer {
            VegapunkSnapshotSelfTest.remove(home)
            VegapunkSnapshotSelfTest.remove(folder)
        }
        for (index, (said, release)) in [("answered: \(taskID)", false), ("", true)].enumerated() {
            let runner = VegapunkSnapshotSelfTest.HeldRunner()
            let actions = makeActions(home: home, runner: runner, folder: folder)
            var outcome: VegapunkActions.Outcome?
            actions.perform(.answer(taskID: taskID, words: words, release: release)) { outcome = $0 }
            guard let invocation = runner.invocations.first, invocation.arguments.count >= 5 else {
                fail("run \(index): the answer did not run: \(String(describing: outcome))", &ok)
                continue
            }
            let file = invocation.arguments[4]
            let expected = [home.appendingPathComponent(VegapunkActions.holdScriptPath).path]
                + VegapunkWrite.answer(taskID: taskID, words: words, release: release).arguments(decisionFile: file)
            check(invocation.executable == "/bin/bash" && invocation.arguments == expected
                    && invocation.cwd == home && invocation.extraEnv["FM_HOME"] == home.path
                    && invocation.timeout == VegapunkActions.writeTimeout,
                  "run \(index): the script, in the home, with the box's argv: \(invocation.arguments.dropFirst())", &ok)
            check(URL(fileURLWithPath: file).deletingLastPathComponent().standardizedFileURL.path
                    == folder.standardizedFileURL.path,
                  "run \(index): the file is in the folder it was given", &ok)
            check(FileManager.default.contents(atPath: file) == Data(words.utf8),
                  "run \(index): while it runs, the file holds exactly the words", &ok)
            check(mode(file) == 0o600, "run \(index): mode \(String(format: "%o", mode(file) ?? 0))", &ok)
            // Run 0 succeeds and run 1 is refused: removed either way.
            runner.complete(0, with: VegapunkSnapshotSelfTest.exited(said, stderr: release ? "refused" : "",
                                                                     status: release ? 1 : 0))
            VegapunkSnapshotSelfTest.spin { outcome != nil }
            check(!FileManager.default.fileExists(atPath: file) && files(in: folder).isEmpty,
                  "run \(index): the file is removed once the run is over (\(String(describing: outcome)))", &ok)
        }
    }

    private static func checkAnUnwritableAnswerFile(_ ok: inout Bool) {
        print("\n-- a file that cannot be written refuses the send --")
        let home = makeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let missing = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fm-vegapunk-missing-\(UUID().uuidString)", isDirectory: true)
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        let actions = makeActions(home: home, runner: runner, folder: missing)
        let outcomes = perform(actions, .answer(taskID: taskID, words: words, release: false))
        if case .refused(.answerFileNotWritten)? = outcomes.first, outcomes.count == 1 {
            check(runner.invocations.isEmpty, "and nothing ran", &ok)
        } else {
            fail("an answer file that cannot be written: \(outcomes)", &ok)
        }
    }

    // MARK: 5 - outcomes

    private static func checkTheOutcomes(_ ok: inout Bool) {
        print("\n-- only exit 0 is done, and a refusal is shown as printed --")
        let script = "fm-captain-hold.sh"
        func outcome(_ result: SubprocessResult) -> VegapunkActions.Outcome {
            VegapunkActions.outcome(of: result, script: script, timeout: 60)
        }
        check(outcome(VegapunkSnapshotSelfTest.exited("answered: \(taskID)")) == .done(output: "answered: \(taskID)"),
              "exit 0 is done, with what it printed", &ok)
        let refusal = "fm-captain-hold: task \(taskID) stays held: the away-posture record exists"
        check(outcome(VegapunkSnapshotSelfTest.exited("", stderr: refusal, status: 1)) == .failed(message: refusal),
              "a refusal is shown as printed", &ok)
        check(outcome(VegapunkSnapshotSelfTest.exited("only on stdout", status: 1)) == .failed(message: "only on stdout"),
              "a refusal on stdout alone still says what it said", &ok)
        check(outcome(VegapunkSnapshotSelfTest.exited("", status: 2))
                == .failed(message: "fm-captain-hold.sh stopped with status 2."),
              "a silent failure names its status", &ok)
        let timedOut = SubprocessResult(outcome: .timedOut, status: -1, stdoutData: Data("answered: x".utf8),
                                        stderrData: Data(), duration: 60)
        if case .unknown(let message) = outcome(timedOut) {
            check(message.contains("not known") && message.contains("60 seconds"),
                  "a timeout is unknown, never done, even with output: \(message)", &ok)
        } else {
            fail("a timeout reads as \(outcome(timedOut))", &ok)
        }
        let launch = SubprocessResult(outcome: .launchFailed, status: -1, stdoutData: Data(),
                                      stderrData: Data("no such file".utf8), duration: 0)
        check(outcome(launch) == .failed(message: "fm-captain-hold.sh could not start (no such file)."),
              "a launch failure is a failure", &ok)
    }

    private static func checkOneWriteACall(_ ok: inout Bool) {
        print("\n-- one write a call at a time --")
        let home = makeHome()
        let folder = scratchFolder()
        defer {
            VegapunkSnapshotSelfTest.remove(home)
            VegapunkSnapshotSelfTest.remove(folder)
        }
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        let actions = makeActions(home: home, runner: runner, folder: folder)
        var first: [VegapunkActions.Outcome] = []
        actions.perform(.answer(taskID: taskID, words: words, release: false)) { first.append($0) }
        check(actions.isSending(taskID) && first.isEmpty, "the first write is running", &ok)
        check(perform(actions, .putAside(taskID: taskID, reason: "Pick A or B", until: "2026-12-18"))
                == [.refused(.busy)], "a second write for the same call is refused", &ok)
        var other: [VegapunkActions.Outcome] = []
        actions.perform(.answer(taskID: "grandline-widget-call", words: words, release: true)) { other.append($0) }
        check(runner.invocations.count == 2 && other.isEmpty, "a write for another call runs beside it", &ok)
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited("answered: \(taskID)"))
        VegapunkSnapshotSelfTest.spin { !first.isEmpty }
        check(first == [.done(output: "answered: \(taskID)")] && !actions.isSending(taskID),
              "it finishes once, and the call is free again: \(first)", &ok)
        runner.complete(1, with: VegapunkSnapshotSelfTest.exited("released: grandline-widget-call"))
        VegapunkSnapshotSelfTest.spin { !other.isEmpty }
    }

    // MARK: The read

    private static func checkTheRead(_ ok: inout Bool) {
        print("\n-- reading the state again is a read, gated by neither --")
        let home = makeHome()
        let folder = scratchFolder()
        defer {
            VegapunkSnapshotSelfTest.remove(home)
            VegapunkSnapshotSelfTest.remove(folder)
        }
        let runner = VegapunkSnapshotSelfTest.HeldRunner(answer: VegapunkSnapshotSelfTest.exited("state: working"))
        let actions = makeActions(home: home, runner: runner, folder: folder)
        AppLockGate.shared.setLocked(true)
        AppSettings.shared.vegapunkAnswersCalls = false
        var outcome: VegapunkActions.Outcome?
        actions.readCrewState(taskID: "grandline-unknown-lane") { outcome = $0 }
        VegapunkSnapshotSelfTest.spin { outcome != nil }
        check(outcome == .done(output: "state: working")
                && runner.invocations.first?.arguments
                    == [home.appendingPathComponent(VegapunkActions.crewStateScriptPath).path, "grandline-unknown-lane"]
                && runner.invocations.first?.timeout == VegapunkActions.readTimeout,
              "it runs locked and with the setting off: \(String(describing: outcome))", &ok)
        var refused: VegapunkActions.Outcome?
        actions.readCrewState(taskID: "--all") { refused = $0 }
        check(refused == .refused(.badTaskID("--all")) && runner.invocations.count == 1, "but never with a flag", &ok)
    }

    // MARK: 6 - a real run

    private static func checkARealRun(_ ok: inout Bool) {
        print("\n-- a real run, through Subprocess, against a stub in a scratch home --")
        let home = makeHome()
        let folder = scratchFolder()
        defer {
            VegapunkSnapshotSelfTest.remove(home)
            VegapunkSnapshotSelfTest.remove(folder)
        }
        let day = today
        let actions = VegapunkActions(home: { home }, temporaryDirectory: folder, today: { day })
        func read(_ name: String) -> String? {
            (try? String(contentsOf: home.appendingPathComponent("state/\(name)"), encoding: .utf8))
        }

        let release = perform(actions, .answer(taskID: taskID, words: words, release: true), timeout: 20)
        check(release == [.done(output: "released: \(taskID)")], "the stub released it: \(release)", &ok)
        let argv = read("argv.txt")?.split(separator: "\n").map(String.init) ?? []
        check(argv.count == 5 && Array(argv.prefix(3)) == ["answer", taskID, "--decision-file"]
                && argv.last == "--release",
              "it got the argv the box showed: \(argv)", &ok)
        check(read("answer-copy.txt") == words, "the file held exactly the words: \(String(describing: read("answer-copy.txt")))", &ok)
        check(read("answer-mode.txt")?.trimmingCharacters(in: .whitespacesAndNewlines) == "600",
              "and was 0600 while it ran: \(String(describing: read("answer-mode.txt")))", &ok)
        check(argv.count == 5 && !FileManager.default.fileExists(atPath: argv[3]) && files(in: folder).isEmpty,
              "and is gone now", &ok)

        // The script's own refusal, as printed, and the card stays open.
        try? Data().write(to: home.appendingPathComponent("state/away"))
        let away = perform(actions, .answer(taskID: taskID, words: words, release: true), timeout: 20)
        check(away == [.failed(message: "fm-captain-hold: task \(taskID) stays held: the away-posture record exists")],
              "a refusal while away is shown as the script said it: \(away)", &ok)
        check(files(in: folder).isEmpty, "and its file is removed too", &ok)

        let aside = perform(actions, .putAside(taskID: taskID, reason: "Pick A or B", until: "2026-12-18"), timeout: 20)
        check(aside == [.done(output: taskID)]
                && read("argv.txt") == "hold\n\(taskID)\n--reason\nPick A or B\n--until\n2026-12-18\n",
              "put aside: \(aside), \(String(describing: read("argv.txt")))", &ok)
    }
}

#endif
