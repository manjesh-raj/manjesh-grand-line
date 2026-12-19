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
//  7. **Phase 4, the merge**: `fm-pr-merge.sh <task-id> <url>` exactly as
//     `FleetDataSource.mergeRun` describes it, the same run Review makes
//     (GL-38); refused with nothing run for red, pending or missing checks,
//     a word that is not the app's green, a bad task id or URL, a locked
//     app, a missing script or home, and a second press while one runs; the
//     answering setting not gating it; only exit 0 merged, the script's
//     refusal as printed, a timeout unknown; a real run against a stub that
//     records its argv and its working folder; and the pull request read,
//     through `gh` at a pinned path, refusing a forge it does not read.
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
                     checkARealRun, checkTheMergeRun, checkWhatAMergeRefuses, checkTheMergeOutcomes,
                     checkOneMergeATask, checkARealMerge, checkThePullRequestReadRuns] {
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

    // MARK: 7 - Phase 4, the merge

    private static let mergeTask = VegapunkCardSelfTest.mergeTask
    private static let mergeURL = VegapunkCardSelfTest.mergeURL

    /// The stub merge script. It records its argv and its working folder
    /// beside itself, then merges as the real one reports it, or refuses as
    /// it does when `state/refuse` exists.
    static let mergeStub = """
        #!/bin/bash
        home="$(cd "$(dirname "$0")/.." && pwd -P)"
        printf '%s\\n' "$@" > "$home/state/merge-argv.txt"
        pwd -P > "$home/state/merge-cwd.txt"
        if [ -e "$home/state/refuse" ]; then
          echo "fm-pr-merge: refusing: required check build is not green at head" >&2
          exit 3
        fi
        echo "merged: $1"
        """

    private static func makeMergeHome() -> URL {
        let home = makeHome()
        let script = home.appendingPathComponent("bin/\(VegapunkActions.mergeScriptName)")
        try? Data(mergeStub.utf8).write(to: script)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return home
    }

    /// Merges and waits for the one callback.
    private static func merge(_ actions: VegapunkActions, task: String = mergeTask, url: String = mergeURL,
                              checks: String = "green", timeout: TimeInterval = 5) -> [VegapunkActions.Outcome] {
        var outcomes: [VegapunkActions.Outcome] = []
        actions.merge(taskID: task, url: url, checks: checks) { outcomes.append($0) }
        VegapunkSnapshotSelfTest.spin(timeout: timeout) { !outcomes.isEmpty }
        VegapunkSnapshotSelfTest.spin(for: 0.05)
        return outcomes
    }

    private static func checkTheMergeRun(_ ok: inout Bool) {
        print("\n-- the merge is fm-pr-merge.sh <task-id> <url>, the run Review makes (GL-38) --")
        let home = makeMergeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let script = home.appendingPathComponent("bin/fm-pr-merge.sh")
        let run = FleetDataSource.mergeRun(taskID: mergeTask, url: mergeURL, home: home)
        check(run == FleetDataSource.MergeRun(script: script, executable: "/bin/bash",
                                              arguments: [script.path, mergeTask, mergeURL], cwd: home,
                                              timeout: FleetDataSource.mergeTimeout)
                && FleetDataSource.mergeTimeout == 300,
              "one description of the run: bash, the script, the task id, the pull request: \(run.arguments)", &ok)
        check(VegapunkActions.displayMerge(taskID: mergeTask, url: mergeURL)
                == "fm-pr-merge.sh grandline-vegapunk-phase0 https://github.com/example/grand-line/pull/662",
              "the card shows exactly that: \(VegapunkActions.displayMerge(taskID: mergeTask, url: mergeURL))", &ok)
        let runner = VegapunkSnapshotSelfTest.HeldRunner(answer: VegapunkSnapshotSelfTest.exited("merged"))
        let outcomes = merge(makeActions(home: home, runner: runner, folder: home))
        let started = runner.invocations
        check(outcomes == [.done(output: "merged")] && started.count == 1,
              "one click is one run, and exit 0 is merged: \(outcomes)", &ok)
        if let one = started.first {
            check(one.executable == run.executable && one.arguments == run.arguments && one.cwd == run.cwd
                    && one.timeout == run.timeout && one.stdin == nil && one.extraEnv.isEmpty,
                  "the run started is the run described, with nothing on stdin: \(one.arguments)", &ok)
            check(one.arguments.dropFirst() == [mergeTask, mergeURL],
                  "the task id goes first, so the script can find the task's row", &ok)
        }
    }

    private static func checkWhatAMergeRefuses(_ ok: inout Bool) {
        print("\n-- refused before anything runs --")
        let home = makeMergeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        func refused(_ name: String, task: String = mergeTask, url: String = mergeURL, checks: String = "green",
                     in where_: URL? = nil, _ expected: VegapunkActions.Refusal) {
            let runner = VegapunkSnapshotSelfTest.HeldRunner()
            let outcomes = merge(makeActions(home: where_ ?? home, runner: runner, folder: home), task: task, url: url,
                                 checks: checks)
            check(outcomes == [.refused(expected)] && runner.invocations.isEmpty,
                  "\(name): refused as \(expected), with nothing run: \(outcomes)", &ok)
        }
        for word in ["red", "pending", "none", "", "GREEN", "green "] {
            refused("checks \"\(word)\"", checks: word, .notReady(VegapunkMergeGate.checksWords(word)))
        }
        for bad in ["-rf", "two words", "", "--admin"] {
            refused("task id \"\(bad)\"", task: bad, .badTaskID(bad))
        }
        for url in ["https://gitlab.com/a/b/-/merge_requests/1", "--admin", "https://github.com/a/b/pull/1 --admin",
                    "file:///tmp/pull/1", "https://github.com/a/b/issues/1"] {
            refused("URL \"\(url)\"", url: url, .badPullRequest(url))
        }
        let bare = VegapunkSnapshotSelfTest.makeHome(script: nil)
        defer { VegapunkSnapshotSelfTest.remove(bare) }
        refused("a home with no merge script", in: bare,
                .scriptMissing(path: bare.appendingPathComponent("bin/fm-pr-merge.sh").path))
        let nowhere = home.appendingPathComponent("not-a-home", isDirectory: true)
        refused("no firstmate home", in: nowhere, .noHome(path: nowhere.path))
        AppLockGate.shared.setLocked(true)
        refused("a locked app, checks green", .mergeLocked)
        refused("a locked app says the lock before the checks", checks: "red", .mergeLocked)
        AppLockGate.shared.setLocked(false)

        // The answering setting is about answering a call. Off, a merge with
        // green checks still runs.
        AppSettings.shared.vegapunkAnswersCalls = false
        let runner = VegapunkSnapshotSelfTest.HeldRunner(answer: VegapunkSnapshotSelfTest.exited("merged"))
        let outcomes = merge(makeActions(home: home, runner: runner, folder: home))
        check(outcomes == [.done(output: "merged")] && runner.invocations.count == 1,
              "with answering off, a merge still runs on its own click: \(outcomes)", &ok)
        check(!AppSettings.shared.vegapunkAnswersCalls, "and merging left the answering setting off", &ok)
    }

    private static func checkTheMergeOutcomes(_ ok: inout Bool) {
        print("\n-- only exit 0 merged (GL-14) --")
        let timeout = FleetDataSource.mergeTimeout
        let said = "fm-pr-merge: refusing: required check build is not green at head"
        let failed = VegapunkActions.mergeOutcome(of: VegapunkSnapshotSelfTest.exited("", stderr: said, status: 3),
                                                  timeout: timeout)
        check(failed == .failed(message: said), "the script's refusal, as it printed it: \(failed)", &ok)
        let silent = VegapunkActions.mergeOutcome(of: VegapunkSnapshotSelfTest.exited("", status: 1), timeout: timeout)
        check(silent == .failed(message: "fm-pr-merge.sh stopped with status 1."), "a silent failure says so", &ok)
        let late = VegapunkActions.mergeOutcome(
            of: SubprocessResult(outcome: .timedOut, status: -1, stdoutData: Data(), stderrData: Data(), duration: 300),
            timeout: timeout)
        if case .unknown(let words) = late {
            check(words.contains("not known whether the pull request merged") && words.contains("300 seconds"),
                  "a timeout is unknown, never merged: \(words)", &ok)
        } else {
            fail("a timeout read as \(late)", &ok)
        }
        let unstarted = VegapunkActions.mergeOutcome(
            of: SubprocessResult(outcome: .launchFailed, status: -1, stdoutData: Data(), stderrData: Data(), duration: 0),
            timeout: timeout)
        if case .failed(let words) = unstarted {
            check(words.contains("could not start"), "a script that could not start failed: \(words)", &ok)
        } else {
            fail("a launch failure read as \(unstarted)", &ok)
        }
        check(VegapunkActions.mergeOutcome(of: VegapunkSnapshotSelfTest.exited("merged #662"), timeout: timeout)
                == .done(output: "merged #662"),
              "exit 0 is done, with what the script printed", &ok)
    }

    private static func checkOneMergeATask(_ ok: inout Bool) {
        print("\n-- one merge a task at a time --")
        let home = makeMergeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        let actions = makeActions(home: home, runner: runner, folder: home)
        var first: [VegapunkActions.Outcome] = []
        actions.merge(taskID: mergeTask, url: mergeURL, checks: "green") { first.append($0) }
        check(actions.isMerging(mergeTask) && runner.invocations.count == 1, "the first press runs", &ok)
        let second = merge(actions)
        check(second == [.refused(.busy)] && runner.invocations.count == 1,
              "a second press while it runs is refused, with nothing run: \(second)", &ok)
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited("merged"))
        VegapunkSnapshotSelfTest.spin { !first.isEmpty }
        check(first == [.done(output: "merged")] && !actions.isMerging(mergeTask),
              "the first finishes once: \(first)", &ok)
    }

    private static func checkARealMerge(_ ok: inout Bool) {
        print("\n-- a real merge run, through Subprocess, against a stub in a scratch home --")
        let home = makeMergeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let actions = VegapunkActions(home: { home }, temporaryDirectory: home, today: { today })
        func read(_ name: String) -> String? {
            try? String(contentsOf: home.appendingPathComponent("state/\(name)"), encoding: .utf8)
        }
        let merged = merge(actions, timeout: 20)
        check(merged == [.done(output: "merged: \(mergeTask)")], "the stub merged it: \(merged)", &ok)
        check(read("merge-argv.txt") == "\(mergeTask)\n\(mergeURL)\n",
              "it got the task id and the pull request, and nothing else: \(String(describing: read("merge-argv.txt")))",
              &ok)
        check(read("merge-cwd.txt")?.trimmingCharacters(in: .whitespacesAndNewlines)
                == CodeSandbox.realPath(home.path),
              "it ran in the firstmate home: \(String(describing: read("merge-cwd.txt")))", &ok)
        try? Data().write(to: home.appendingPathComponent("state/refuse"))
        let refused = merge(actions, timeout: 20)
        check(refused == [.failed(message: "fm-pr-merge: refusing: required check build is not green at head")],
              "the script's own refusal is shown as it said it: \(refused)", &ok)
    }

    private static func checkThePullRequestReadRuns(_ ok: inout Bool) {
        print("\n-- the pull request read: gh at a pinned path, GitHub only --")
        let home = makeMergeHome()
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let reply = """
            {"number": 662, "title": "Vegapunk", "url": "\(mergeURL)", "state": "OPEN", "isDraft": false,
             "additions": 3, "deletions": 1, "mergeable": "MERGEABLE",
             "statusCheckRollup": [{"name": "build", "conclusion": "SUCCESS"}], "body": ""}
            """
        func reader(_ runner: VegapunkSnapshotSelfTest.HeldRunner, gh: String?) -> VegapunkActions {
            let day = today
            return VegapunkActions(home: { home }, runner: runner.run, temporaryDirectory: home, today: { day },
                                   ghPath: { gh })
        }
        func read(_ actions: VegapunkActions, _ url: String = mergeURL) -> [VegapunkPullRequestReading] {
            var readings: [VegapunkPullRequestReading] = []
            actions.readPullRequest(url: url) { readings.append($0) }
            VegapunkSnapshotSelfTest.spin { !readings.isEmpty }
            VegapunkSnapshotSelfTest.spin(for: 0.05)
            return readings
        }
        let runner = VegapunkSnapshotSelfTest.HeldRunner(answer: VegapunkSnapshotSelfTest.exited(reply))
        let readings = read(reader(runner, gh: "/opt/fake/gh"))
        check(readings.count == 1 && readings.first?.pullRequest?.checks == "green"
                && readings.first == .read(readings.first?.pullRequest ?? VegapunkCardSelfTest.pr(), at: today),
              "one reading, green, stamped with when it was read: \(readings)", &ok)
        if let one = runner.invocations.first {
            check(runner.invocations.count == 1 && one.executable == "/opt/fake/gh"
                    && one.arguments == VegapunkPullRequestReader.arguments(url: mergeURL)
                    && one.timeout == VegapunkPullRequestReader.timeout && one.stdin == nil,
                  "gh pr view, at the path it was given, bounded: \(one.arguments)", &ok)
        } else {
            fail("nothing was read", &ok)
        }
        let none = VegapunkSnapshotSelfTest.HeldRunner()
        check(read(reader(none, gh: nil)) == [.failed("gh is not installed, so the checks could not be read.", at: today)]
                && none.invocations.isEmpty,
              "no gh: said, and nothing run", &ok)
        let elsewhere = "https://gitlab.com/a/b/-/merge_requests/1"
        let other = read(reader(none, gh: "/opt/fake/gh"), elsewhere)
        check(other.count == 1 && other.first?.pullRequest == nil && none.invocations.isEmpty
                && VegapunkMergeGate.state(other.first ?? .notRead, taskID: mergeTask) != .ready,
              "a forge it does not read is said as such, with nothing run, and never merges: \(other)", &ok)
        let held = VegapunkSnapshotSelfTest.HeldRunner()
        let actions = reader(held, gh: "/opt/fake/gh")
        var first: [VegapunkPullRequestReading] = []
        actions.readPullRequest(url: mergeURL) { first.append($0) }
        actions.readPullRequest(url: mergeURL) { first.append($0) }
        check(held.invocations.count == 1 && actions.isReading(pullRequest: mergeURL),
              "a second read of the same pull request while one runs starts nothing", &ok)
        held.complete(0, with: VegapunkSnapshotSelfTest.exited(reply))
        VegapunkSnapshotSelfTest.spin { !first.isEmpty }
        VegapunkSnapshotSelfTest.spin(for: 0.05)
        check(first.count == 1, "and the one read answers once: \(first.count)", &ok)
    }
}

#endif
