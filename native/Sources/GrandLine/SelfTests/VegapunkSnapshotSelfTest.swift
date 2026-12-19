// Grand Line - native macOS app.
//
// Vegapunk, Phase 0: the fleet snapshot and its one reader, headless
// (`FM_RUN_VEGAPUNK_SNAPSHOT_TESTS`). The desk the page draws from a snapshot
// is `VegapunkDeskSelfTest`.
//
// What it pins:
//
//  1. **The real shape.** `fullJSON` is what `fm-fleet-snapshot.sh --json`
//     printed for a scratch home with four crewmates and twelve backlog
//     rows, with its paths renamed. It carries every key the script writes,
//     most of which this build does not read, and it decodes whole.
//  2. **Missing keys** read as absent (nil, an empty list, an unknown crew
//     state), never as a failed decode and never as zero.
//  3. **Unknown keys and bad values** are ignored: a key a newer firstmate
//     adds, a value of the wrong type, a list element that is not an object.
//  4. **A wrong schema id** is a plain error that names both ids, and
//     something that is not a JSON object is a different one.
//  5. **One run's result** (`interpret`): a launch failure, a timeout, a
//     non-zero exit with its first stderr line, and the two decode failures.
//  6. **A real run** of a stub script in a scratch home under the temporary
//     directory, through the one subprocess runner: the arguments, the
//     working directory and `FM_HOME` it gets, a non-zero exit and a timeout.
//     `ExternalToolGuard` refuses the same invocation pointed at a home
//     outside the temporary directory, so no suite can reach the captain's
//     real fleet through this reader.
//  7. **No home and no script** are their own states.
//  8. **The watchdog** settles a read whose answer never comes, and a late
//     answer from a pass already settled is dropped.
//  9. **Pacing**: a read when the page appears, none again while it is
//     fresh, one on Refresh, none while inactive, a real FSEvents append to
//     the backlog reading once after its settle, a sibling file not reading,
//     and a change during a read asking for one more read rather than a
//     queue of them. The source holds no timer at all.
// 10. **Phase 6, who it reads for.** Each surface asks on its own: the count
//     on the menu-bar item alone reads and watches, the page going leaves
//     it watching, the last surface going stops it, and a change with only
//     the count seen waits out `ambientSpacing` until a surface the captain
//     opened brings back the page's pace.

#if FM_SELFTESTS

import Foundation

enum VegapunkSnapshotSelfTest {

    static func run() -> Bool {
        var ok = true
        for check in [checkTheRealShape, checkAnEmptyFleet, checkMissingKeys, checkUnknownKeysAndBadValues,
                      checkSchemaAndNotJSON, checkInterpret, checkTheInvocationAndTheGuard, checkARealRun,
                      checkAFailedAndATimedOutRun, checkNoHomeAndNoScript, checkTheWatchdog,
                      checkAFailureKeepsTheLastGoodSnapshot, checkPacing, checkTheWatcherFilter,
                      checkABacklogChangeReadsOnce, checkAChangeDuringAReadAsksForOneMore, checkThereIsNoTimer,
                      checkEachSurfaceAsksOnItsOwn, checkTheCountAloneKeepsASlowerPace] {
            var caseOK = true
            check(&caseOK)
            ok = ok && caseOK
        }
        print(ok ? "VegapunkSnapshotSelfTest: all checks passed" : "VegapunkSnapshotSelfTest: FAILED")
        return ok
    }

    // MARK: 1 - the real shape

    private static func checkTheRealShape(_ ok: inout Bool) {
        print("\n-- the real shape decodes whole --")
        // The fixture's own discriminating power: it really carries keys this
        // build never reads, so "unknown keys are ignored" is not vacuous.
        for key in ["\"requires_child_metadata\"", "\"actions\"", "\"secondmate_current\"", "\"contributions\"",
                    "\"agent_alive\"", "\"spawn_gen\""] {
            check(fullJSON.contains(key), "the fixture should carry the unread key \(key)", &ok)
        }
        guard let snapshot = fullSnapshot() else {
            fail("the real-shaped fixture did not decode", &ok)
            return
        }
        check(snapshot.schema == VegapunkFleetSnapshot.schemaID, "schema \(snapshot.schema)", &ok)
        check(snapshot.generated == Date(timeIntervalSince1970: 1_797_501_600),
              "generated read as \(String(describing: snapshot.generated))", &ok)
        check(snapshot.fmHome == "/tmp/fm-fixture-home", "fm_home \(String(describing: snapshot.fmHome))", &ok)
        check(snapshot.backlog.present == true && snapshot.backlog.records.count == 12,
              "backlog present with 12 rows, got \(snapshot.backlog.records.count)", &ok)
        check(snapshot.tasks.map { $0.id ?? "-" } == ["grandline-energy-scout", "grandline-lock-fix",
                                                      "grandline-unknown-lane", "grandline-vegapunk-phase0"],
              "tasks \(snapshot.tasks.map { $0.id ?? "-" })", &ok)

        let records = snapshot.backlog.records
        let phase0 = records[0]
        check(phase0.id == "grandline-vegapunk-phase0" && phase0.state == .inFlight && phase0.kind == "ship"
                && phase0.title == "Vegapunk phase 0, the desk" && phase0.since == "2026-12-17"
                && phase0.prURL == "https://github.com/example/grand-line/pull/662" && phase0.links.count == 1
                && phase0.structured == true && !phase0.isCaptainHold,
              "the first row read as \(phase0)", &ok)

        let live = records[4]
        check(live.id == "grandline-palette-call" && live.holdBucket == .live && live.captainActionable == true
                && live.isWaitingOnCaptain && live.holdAgeDays == 1 && live.holdKind == "captain"
                && live.holdReason == "Pick A or B for the palette. A keeps the blue hour, B goes warm."
                && live.bodyLines == ["Captain hold set: 2026-12-16T09:00:00Z"],
              "the live hold read as \(live)", &ok)
        let dated = records[5]
        check(dated.holdBucket == .dated && dated.holdUntil == "2026-12-20" && !dated.isWaitingOnCaptain,
              "the dated hold read as \(dated)", &ok)
        let aged = records[6]
        check(aged.holdBucket == .aged && aged.holdAgeDays == 46 && !aged.isWaitingOnCaptain,
              "the aged hold read as \(aged)", &ok)
        let gated = records[7]
        check(gated.holdBucket == .blocked && gated.unresolvedBlockerIDs == ["grandline-lock-fix"]
                && !gated.isWaitingOnCaptain,
              "the blocked hold read as \(gated)", &ok)
        let note = records[9]
        check(note.id == nil && note.structured == false && note.isUnstructured && note.raw == "free-form handoff note"
                && note.unresolvedBlockerIDs.isEmpty,
              "the free-form line read as \(note)", &ok)
        let landed = records[10]
        check(landed.state == .done && landed.completion?.verb == "merged" && landed.completedOn == "2026-12-16",
              "the landed row read as \(landed)", &ok)

        guard let lockFix = snapshot.task(id: "grandline-lock-fix") else {
            fail("no lock-fix task", &ok)
            return
        }
        check(lockFix.openDecisions == [.init(key: "lock-copy", verb: "needs-decision",
                                              summary: "Should the lock screen say Locked or Grand Line is locked?")],
              "the open decision read as \(lockFix.openDecisions)", &ok)
        check(lockFix.crewState == .parked && lockFix.currentState?.source == "status-log"
                && lockFix.currentState?.observedAt == "2026-12-17T10:00:00Z",
              "the crew state read as \(String(describing: lockFix.currentState))", &ok)
        check(lockFix.lastEvent?.state == "needs-decision" && lockFix.lastEvent?.ageSeconds == 21600
                && lockFix.pendingDecision == true && lockFix.blockedEvent == false,
              "the last event and hints read as \(String(describing: lockFix.lastEvent))", &ok)
        check(lockFix.worktreePresent == true && lockFix.reportPresent == false && lockFix.endpointExists == true
                && lockFix.endpointStatus == "unknown" && lockFix.prURL == nil && !lockFix.isRemote
                && lockFix.backend == "tmux" && lockFix.harness == "claude",
              "the paths, endpoint and PR read as \(lockFix)", &ok)
        check(lockFix.backlog?.id == "grandline-lock-fix" && lockFix.backlog?.state == .inFlight,
              "the task's own backlog row read as \(String(describing: lockFix.backlog))", &ok)
        let unknown = snapshot.task(id: "grandline-unknown-lane")
        check(unknown?.crewState == .unknown && unknown?.lastEvent?.state == "working"
                && unknown?.worktreePresent == false,
              "the unknown lane read as \(String(describing: unknown))", &ok)
        check(snapshot.task(id: "grandline-vegapunk-phase0")?.prURL == "https://github.com/example/grand-line/pull/662",
              "the PR url comes from the task's own pr block", &ok)
        check(snapshot.scoutReports.map(\.id) == ["grandline-energy-scout"], "scout reports", &ok)
        check(snapshot.mainInventory?.valid == false
                && snapshot.mainInventory?.reason == "unstructured current backlog row"
                && snapshot.mainInventory?.unstructuredCurrentCount == 1,
              "main inventory read as \(String(describing: snapshot.mainInventory))", &ok)
    }

    private static func checkAnEmptyFleet(_ ok: inout Bool) {
        print("\n-- an empty fleet is read, and empty --")
        guard let snapshot = try? VegapunkFleetSnapshot.decode(Data(emptyJSON.utf8)) else {
            fail("the empty fleet did not decode", &ok)
            return
        }
        check(snapshot.backlog.present == false && snapshot.backlog.records.isEmpty && snapshot.tasks.isEmpty,
              "an empty home read as \(snapshot.backlog), \(snapshot.tasks.count) tasks", &ok)
        check(snapshot.generated != nil, "an empty fleet still knows when it was read", &ok)
    }

    // MARK: 2 - missing keys

    private static func checkMissingKeys(_ ok: inout Bool) {
        print("\n-- missing keys read as absent --")
        guard let bare = decode(#"{"schema": "fm-fleet-snapshot.v1"}"#) else {
            fail("a snapshot with only a schema did not decode", &ok)
            return
        }
        check(bare.generated == nil && bare.generatedRaw == nil && bare.fmHome == nil && bare.backlog.present == nil
                && bare.backlog.records.isEmpty && bare.tasks.isEmpty && bare.scoutReports.isEmpty
                && bare.mainInventory == nil,
              "a bare snapshot read as \(bare)", &ok)

        let sparse = decode(#"""
        {"schema": "fm-fleet-snapshot.v1",
         "backlog": {"records": [{"id": "only-an-id"}]},
         "tasks": [{"id": "only-an-id"}, {"id": "no-state", "current_state": {}}]}
        """#)
        let record = sparse?.backlog.records.first
        check(record?.id == "only-an-id" && record?.state == .other("") && record?.links == []
                && record?.holdBucket == nil && record?.isCaptainHold == false && record?.isWaitingOnCaptain == false
                && record?.completedOn == nil && record?.holdAgeDays == nil,
              "a record with only an id read as \(String(describing: record))", &ok)
        let task = sparse?.tasks.first
        check(task?.crewState == .unknown && task?.openDecisions == [] && task?.isRemote == false
                && task?.worktreePresent == nil && task?.reportPresent == nil && task?.backlog == nil,
              "a task with only an id read as \(String(describing: task))", &ok)
        check(sparse?.tasks.last?.crewState == .unknown, "an empty current_state is Unknown, never Working", &ok)
        check(VegapunkCrewState(raw: nil) == .unknown && VegapunkCrewState(raw: "unknown") == .unknown
                && VegapunkCrewState(raw: "working") == .working && VegapunkCrewState(raw: "napping") == .other("napping"),
              "crew states map as firstmate names them", &ok)
    }

    // MARK: 3 - unknown keys and bad values

    private static func checkUnknownKeysAndBadValues(_ ok: inout Bool) {
        print("\n-- unknown keys and bad values are ignored --")
        let plain = decode(#"""
        {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z",
         "backlog": {"present": true, "records": [{"id": "a", "state": "queued", "hold_bucket": "live",
                     "captain_actionable": true, "hold_age_days": 2}]},
         "tasks": [{"id": "a", "current_state": {"state": "working"},
                    "hints": {"open_decisions": [{"key": "k", "summary": "Which one?"}]}}]}
        """#)
        let decorated = decode(#"""
        {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z", "future_top": {"x": [1, 2]},
         "backlog": {"present": true, "future_backlog": true,
                     "records": [{"id": "a", "state": "queued", "hold_bucket": "live", "captain_actionable": true,
                                  "hold_age_days": 2, "future_record": {"deep": null}}]},
         "tasks": [{"id": "a", "future_task": 7, "current_state": {"state": "working", "future_state": "x"},
                    "paths": {"future_path": {"present": true}},
                    "hints": {"future_hint": [], "open_decisions": [{"key": "k", "summary": "Which one?",
                                                                     "future_decision": 1}]}}]}
        """#)
        check(plain != nil && plain == decorated, "unknown keys at every level changed the reading", &ok)

        let wrongTypes = decode(#"""
        {"schema": "fm-fleet-snapshot.v1", "generated": 12,
         "backlog": {"present": "yes", "records": [{"id": 5, "title": "kept", "hold_age_days": "three",
                     "links": "not-a-list", "captain_actionable": "true", "state": "queued"}]},
         "tasks": {"not": "a list"}}
        """#)
        let record = wrongTypes?.backlog.records.first
        check(wrongTypes != nil && wrongTypes?.generated == nil && wrongTypes?.backlog.present == nil
                && wrongTypes?.tasks.isEmpty == true,
              "values of the wrong type should read as absent, got \(String(describing: wrongTypes))", &ok)
        check(record?.title == "kept" && record?.id == nil && record?.holdAgeDays == nil && record?.links == []
                && record?.captainActionable == nil && record?.state == .queued,
              "a record with bad values should keep its good ones, got \(String(describing: record))", &ok)

        let badElements = decode(#"""
        {"schema": "fm-fleet-snapshot.v1",
         "backlog": {"records": [1, "two", {"id": "kept"}, null, [3]]},
         "tasks": [{"id": "t1"}, false, {"id": "t2", "hints": {"open_decisions": ["x", {"key": "k"}]}}]}
        """#)
        check(badElements?.backlog.records.map { $0.id ?? "-" } == ["kept"],
              "only the object rows survive, got \(String(describing: badElements?.backlog.records.map(\.id)))", &ok)
        check(badElements?.tasks.map { $0.id ?? "-" } == ["t1", "t2"]
                && badElements?.tasks.last?.openDecisions.map(\.key) == ["k"],
              "bad task and decision elements should be skipped, got \(String(describing: badElements?.tasks))", &ok)
    }

    // MARK: 4 - the schema

    private static func checkSchemaAndNotJSON(_ ok: inout Bool) {
        print("\n-- a wrong schema id is a plain error --")
        func error(_ json: String) -> VegapunkSnapshotError? {
            do {
                _ = try VegapunkFleetSnapshot.decode(Data(json.utf8))
                return nil
            } catch let error as VegapunkSnapshotError {
                return error
            } catch {
                return nil
            }
        }
        check(error(#"{"schema": "fm-fleet-snapshot.v2", "tasks": []}"#) == .wrongSchema(found: "fm-fleet-snapshot.v2"),
              "a v2 snapshot", &ok)
        check(error(#"{"tasks": []}"#) == .wrongSchema(found: nil), "no schema", &ok)
        check(error(#"{"schema": 1}"#) == .wrongSchema(found: nil), "a numeric schema", &ok)
        check(error(#"{"schema": "fm-fleet-snapshot.v2", "backlog": "garbage"}"#)
                == .wrongSchema(found: "fm-fleet-snapshot.v2"),
              "the schema is checked before anything else is read", &ok)
        check(error("not json") == .notJSON && error("[1, 2]") == .notJSON && error("") == .notJSON,
              "text, a list and nothing are not a snapshot", &ok)
        let words = VegapunkReadFailure.wrongSchema(found: "fm-fleet-snapshot.v2").summary
        check(words.contains("fm-fleet-snapshot.v2") && words.contains(VegapunkFleetSnapshot.schemaID),
              "the failure should name both schema ids: \(words)", &ok)
        check(VegapunkReadFailure.wrongSchema(found: nil).summary.contains("no schema id"),
              "a missing id says so", &ok)
    }

    // MARK: 5 - one run's result

    private static func checkInterpret(_ ok: inout Bool) {
        print("\n-- one run's result --")
        func interpret(_ result: SubprocessResult) -> Result<VegapunkFleetSnapshot, VegapunkReadFailure> {
            VegapunkSnapshotSource.interpret(result, timeout: 60)
        }
        check(interpret(.launchFailure("refused: not in a temp dir")) == .failure(.launchFailed("refused: not in a temp dir")),
              "a launch failure keeps its reason", &ok)
        let timedOut = SubprocessResult(outcome: .timedOut, status: Subprocess.timedOutStatus, stdoutData: Data(),
                                        stderrData: Data(), duration: 60)
        check(interpret(timedOut) == .failure(.timedOut(seconds: 60)), "a timeout", &ok)
        check(interpret(exited("", stderr: "fm-fleet-snapshot: the backlog is locked\nusage: ...", status: 3))
                == .failure(.exited(status: 3, message: "fm-fleet-snapshot: the backlog is locked")),
              "a non-zero exit keeps its first stderr line", &ok)
        check(interpret(exited("only stdout\n", status: 1)) == .failure(.exited(status: 1, message: "only stdout")),
              "with no stderr, the first stdout line", &ok)
        check(interpret(exited(#"{"schema": "other"}"#)) == .failure(.wrongSchema(found: "other")), "a wrong schema", &ok)
        check(interpret(exited("Traceback")) == .failure(.notJSON), "not JSON", &ok)
        if case .success(let snapshot) = interpret(exited(fullJSON)) {
            check(snapshot.backlog.records.count == 12, "the fixture through interpret", &ok)
        } else {
            fail("the fixture should interpret as a snapshot", &ok)
        }
        for failure in [VegapunkReadFailure.scriptMissing(path: "/x"), .launchFailed("e"), .timedOut(seconds: 60),
                        .exited(status: 2, message: ""), .notJSON, .wrongSchema(found: "v9"), .watchdog(seconds: 75)] {
            check(failure.summary.hasSuffix("."), "a failure's words are a sentence: \(failure.summary)", &ok)
        }
    }

    // MARK: 6 - the invocation and a real run

    private static func checkTheInvocationAndTheGuard(_ ok: inout Bool) {
        print("\n-- the invocation, and the guard that keeps a suite off the real fleet --")
        let home = makeHome(script: successScript)
        defer { remove(home) }
        let runner = HeldRunner()
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: quick)
        source.refresh()
        guard let invocation = runner.invocations.first else {
            fail("a refresh should start one run", &ok)
            return
        }
        let script = home.appendingPathComponent(VegapunkSnapshotSource.scriptPath).path
        check(invocation.executable == "/bin/bash" && invocation.arguments == [script, "--json"]
                && invocation.cwd == home && invocation.extraEnv == ["FM_HOME": home.path]
                && invocation.timeout == quick.timeout,
              "the run is bash on the home's script with --json, in the home: \(invocation)", &ok)
        check(ExternalToolGuard.isActive, "the guard is armed in a self-test process", &ok)
        check(ExternalToolGuard.refusal(executable: invocation.executable, arguments: invocation.arguments,
                                        cwd: invocation.cwd) == nil,
              "a scratch home under the temporary directory may run", &ok)
        let real = "/Users/nobody/firstmate"
        let moved = invocation.arguments.map { $0.replacingOccurrences(of: home.path, with: real) }
        let refusal = ExternalToolGuard.refusal(executable: invocation.executable, arguments: moved,
                                                cwd: URL(fileURLWithPath: real))
        check(refusal?.contains("fm-fleet-snapshot.sh") == true,
              "the same run against a home outside the temporary directory must be refused, got \(String(describing: refusal))", &ok)
        runner.complete(0, with: exited(stubJSON(home: home.path)))
        spin { !source.isReading }
    }

    private static func checkARealRun(_ ok: inout Bool) {
        print("\n-- a real run through the one subprocess runner --")
        let home = makeHome(script: successScript)
        defer { remove(home) }
        let source = VegapunkSnapshotSource(home: { home }, timing: quick)
        var changes = 0
        source.observe { changes += 1 }
        source.refresh()
        check(source.reading == .reading && source.isReading, "a first read is .reading at once", &ok)
        spin { !source.isReading }
        guard case .read(let snapshot, _) = source.reading else {
            fail("the stub should have been read, got \(source.reading)", &ok)
            return
        }
        check(snapshot.fmHome == home.path, "FM_HOME reached the script: \(String(describing: snapshot.fmHome))", &ok)
        let cwd = snapshot.backlog.path.map { ($0 as NSString).deletingLastPathComponent }
        check(cwd == CodeSandbox.realPath(home.appendingPathComponent("data").path),
              "the script ran in the home, got \(String(describing: cwd))", &ok)
        check(snapshot.backlog.records.first?.id == "stub-task" && snapshot.tasks.first?.crewState == .working,
              "the stub's rows came through", &ok)
        check(changes == 2, "an observer hears the start and the end, heard \(changes)", &ok)
    }

    private static func checkAFailedAndATimedOutRun(_ ok: inout Bool) {
        print("\n-- a failed run and a timed-out run --")
        let failing = makeHome(script: "#!/bin/bash\necho 'fm-fleet-snapshot: the backlog is locked' >&2\nexit 3\n")
        defer { remove(failing) }
        let source = VegapunkSnapshotSource(home: { failing }, timing: quick)
        source.refresh()
        spin { !source.isReading }
        if case .failed(let failure, _, let last, let lastReadAt) = source.reading {
            check(failure == .exited(status: 3, message: "fm-fleet-snapshot: the backlog is locked")
                    && last == nil && lastReadAt == nil,
                  "a failed first read keeps no snapshot: \(failure)", &ok)
        } else {
            fail("a non-zero exit should read as failed, got \(source.reading)", &ok)
        }

        let slow = makeHome(script: "#!/bin/bash\nexec sleep 30\n")
        defer { remove(slow) }
        var timing = quick
        timing.timeout = 1
        let slowSource = VegapunkSnapshotSource(home: { slow }, timing: timing)
        let started = Date()
        slowSource.refresh()
        spin(timeout: 15) { !slowSource.isReading }
        if case .failed(let failure, _, _, _) = slowSource.reading {
            check(failure == .timedOut(seconds: 1), "the run was bounded: \(failure)", &ok)
        } else {
            fail("a script that never finishes should time out, got \(slowSource.reading)", &ok)
        }
        check(Date().timeIntervalSince(started) < 10, "the bound held, took \(Date().timeIntervalSince(started))s", &ok)
    }

    // MARK: 7 - no home and no script

    private static func checkNoHomeAndNoScript(_ ok: inout Bool) {
        print("\n-- no home and no script --")
        let nowhere = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("fm-vegapunk-none-\(UUID().uuidString)")
        let runner = HeldRunner()
        let noHome = VegapunkSnapshotSource(home: { nowhere }, runner: runner.run, timing: quick)
        noHome.refresh()
        check(noHome.reading == .noHome(path: nowhere.path) && !noHome.isReading && runner.invocations.isEmpty,
              "no home reads as .noHome without running anything, got \(noHome.reading)", &ok)

        let older = makeHome(script: nil)
        defer { remove(older) }
        let noScript = VegapunkSnapshotSource(home: { older }, runner: runner.run, timing: quick)
        noScript.refresh()
        let script = older.appendingPathComponent(VegapunkSnapshotSource.scriptPath).path
        if case .failed(.scriptMissing(let path), _, nil, nil) = noScript.reading {
            check(path == script, "the missing script is named: \(path)", &ok)
        } else {
            fail("a home with no snapshot script should say so, got \(noScript.reading)", &ok)
        }
        check(runner.invocations.isEmpty, "nothing ran", &ok)
    }

    // MARK: 8 - the watchdog

    private static func checkTheWatchdog(_ ok: inout Bool) {
        print("\n-- the watchdog, and a late answer from a settled pass --")
        let home = makeHome(script: successScript)
        defer { remove(home) }
        let runner = HeldRunner()
        var timing = quick
        timing.watchdog = 0.6
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: timing)
        source.refresh()
        spin { !source.isReading }
        if case .failed(.watchdog(let seconds), _, nil, nil) = source.reading {
            check(seconds == 1, "the watchdog names its bound: \(seconds)", &ok)
        } else {
            fail("a run that never answers should be settled by the watchdog, got \(source.reading)", &ok)
        }
        // The first pass answers late: dropped.
        runner.complete(0, with: exited(stubJSON(home: home.path)))
        spin(for: 0.3)
        if case .failed(.watchdog, _, _, _) = source.reading {} else {
            fail("a late answer from a settled pass must be dropped, got \(source.reading)", &ok)
        }
        // A second pass, and the first pass's answer arriving during it again.
        source.refresh()
        check(source.reading == .reading && runner.invocations.count == 2, "a second pass started", &ok)
        runner.complete(0, with: exited(stubJSON(home: home.path)))
        spin(for: 0.3)
        check(source.reading == .reading && source.isReading,
              "the first pass's answer must not settle the second, got \(source.reading)", &ok)
        runner.complete(1, with: exited(stubJSON(home: home.path)))
        spin { !source.isReading }
        if case .read = source.reading {} else {
            fail("the second pass's own answer settles it, got \(source.reading)", &ok)
        }
    }

    private static func checkAFailureKeepsTheLastGoodSnapshot(_ ok: inout Bool) {
        print("\n-- a failed refresh keeps the last good snapshot and its time --")
        let home = makeHome(script: successScript)
        defer { remove(home) }
        let runner = HeldRunner()
        let clock = Clock(Date(timeIntervalSince1970: 1_797_501_600))
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: quick, now: clock.read)
        source.refresh()
        runner.complete(0, with: exited(stubJSON(home: home.path)))
        spin { !source.isReading }
        guard case .read(let good, let readAt) = source.reading else {
            fail("the first read should succeed, got \(source.reading)", &ok)
            return
        }
        clock.advance(120)
        source.refresh()
        check(source.reading == .read(good, at: readAt) && source.isReading,
              "a refresh over a good read keeps it on the page while it runs", &ok)
        runner.complete(1, with: exited("", stderr: "boom", status: 2))
        spin { !source.isReading }
        check(source.reading == .failed(.exited(status: 2, message: "boom"), at: clock.read(), last: good,
                                        lastReadAt: readAt),
              "the failure carries the last good snapshot and when it was read, got \(source.reading)", &ok)
        check(source.reading.snapshot == good, "the page still has a snapshot to draw", &ok)
    }

    // MARK: 9 - pacing

    private static func checkPacing(_ ok: inout Bool) {
        print("\n-- reads when the page appears, not again while fresh, and on Refresh --")
        let home = makeHome(script: successScript)
        defer { remove(home) }
        let runner = HeldRunner(answer: exited(stubJSON(home: home.path)))
        var timing = quick
        timing.freshFor = 60
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: timing)
        check(source.reading == .notRead && source.debugReadsStarted == 0, "nothing reads before the page is shown", &ok)
        source.setActive(true)
        spin { !source.isReading }
        check(source.debugReadsStarted == 1 && source.debugIsWatching, "showing the page reads once and watches", &ok)
        source.setActive(false)
        check(!source.debugIsWatching, "hiding the page stops the watcher", &ok)
        source.setActive(true)
        spin(for: 0.2)
        check(source.debugReadsStarted == 1, "showing it again while the read is fresh does not read", &ok)
        source.refresh()
        spin { !source.isReading }
        check(source.debugReadsStarted == 2, "Refresh reads", &ok)
        source.setActive(false)

        var stale = quick
        stale.freshFor = 0
        let again = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: stale)
        again.setActive(true)
        spin { !again.isReading }
        again.setActive(false)
        again.setActive(true)
        spin { !again.isReading }
        check(again.debugReadsStarted == 2, "showing it again after the read went stale reads again", &ok)
        again.setActive(false)
    }

    private static func checkTheWatcherFilter(_ ok: inout Bool) {
        print("\n-- the watcher's filter knows the backlog file --")
        let state = "/Users/captain/firstmate/state"
        let backlog = "/Users/captain/firstmate/data/backlog.md"
        func relevant(_ path: String, watched: Set<String>) -> Bool {
            FleetStateWatcher.isRelevant(paths: [path], flags: [0], stateDirectory: state, knownTaskIDs: [],
                                         watchedFiles: watched)
        }
        check(relevant(backlog, watched: [backlog]), "a change to a watched file is relevant", &ok)
        check(!relevant("/Users/captain/firstmate/data/other.md", watched: [backlog]), "a sibling is not", &ok)
        check(!relevant(backlog, watched: []), "with no watched files the filter is unchanged", &ok)
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("missing-\(UUID().uuidString).md")
        let resolved = FleetStateWatcher.realFilePath(temp)
        let expected = (CodeSandbox.realPath(NSTemporaryDirectory()) as NSString)
            .appendingPathComponent(temp.lastPathComponent)
        // The fixture's own discriminating power: the temporary directory is
        // a symlinked path (`/var` is `/private/var`), so an unresolved path
        // would not match what FSEvents reports.
        check(expected != temp.path, "the temporary directory should be a symlinked path here", &ok)
        check(resolved == expected, "a file that does not exist yet resolves through its folder: \(resolved)", &ok)
    }

    private static func checkABacklogChangeReadsOnce(_ ok: inout Bool) {
        print("\n-- a real backlog append reads once after its settle --")
        let home = makeHome(script: successScript)
        defer { remove(home) }
        let runner = HeldRunner(answer: exited(stubJSON(home: home.path)))
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: quick)
        source.setActive(true)
        spin { !source.isReading }
        // A stream that has only just started can miss a write, and the first
        // read's own churn must not be counted: let one delivery go by.
        spin(for: FleetStateWatcher.latency + 1.5)
        let before = source.debugReadsStarted
        append(home, "data/other.md", "a sibling file\n")
        spin(for: FleetStateWatcher.latency + 1.5)
        check(source.debugReadsStarted == before, "a sibling file in data/ must not read", &ok)
        append(home, "data/backlog.md", "- [ ] new-task - A new task (kind: ship)\n")
        spin(timeout: 10) { source.debugReadsStarted > before && !source.isReading }
        spin(for: FleetStateWatcher.latency + quick.settle + 0.5)
        check(source.debugReadsStarted == before + 1, "a backlog append read once, \(source.debugReadsStarted - before) time(s)", &ok)
        source.setActive(false)
        let inactive = source.debugReadsStarted
        append(home, "data/backlog.md", "- [ ] another - Another (kind: ship)\n")
        spin(for: FleetStateWatcher.latency + quick.settle + 1.5)
        check(source.debugReadsStarted == inactive, "a change while the page is hidden does not read", &ok)
    }

    private static func checkAChangeDuringAReadAsksForOneMore(_ ok: inout Bool) {
        print("\n-- changes during a read ask for one more read, not a queue --")
        let home = makeHome(script: successScript)
        defer { remove(home) }
        let runner = HeldRunner()
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: quick)
        source.setActive(true)
        spin(for: FleetStateWatcher.latency + 1.5)
        check(runner.invocations.count == 1 && source.isReading, "the first read is held open", &ok)
        append(home, "data/backlog.md", "- [ ] one - One (kind: ship)\n")
        spin(for: FleetStateWatcher.latency + 0.8)
        append(home, "state/x.meta", "id=x\n")
        spin(for: FleetStateWatcher.latency + 0.8)
        check(runner.invocations.count == 1, "nothing starts while a read is in flight", &ok)
        runner.complete(0, with: exited(stubJSON(home: home.path)))
        spin(timeout: 5) { runner.invocations.count == 2 }
        spin(for: 1.0)
        check(runner.invocations.count == 2, "two changes during a read asked for exactly one more, got \(runner.invocations.count - 1)", &ok)
        runner.complete(1, with: exited(stubJSON(home: home.path)))
        spin { !source.isReading }
        source.setActive(false)
    }

    private static func checkThereIsNoTimer(_ ok: inout Bool) {
        print("\n-- the source holds no timer (the script is not a pure read) --")
        guard let dir = SelfTestSources.appSourceDirectory(),
              let text = try? String(contentsOf: dir.appendingPathComponent("VegapunkSnapshotSource.swift"), encoding: .utf8),
              text.contains("final class VegapunkSnapshotSource") else {
            print("  SKIP - app sources not next to this binary")
            return
        }
        for marker in ["Timer.scheduledTimer", "Timer(", "DispatchSource.makeTimerSource", "repeating:"] {
            check(!text.contains(marker), "VegapunkSnapshotSource.swift must not run on a timer (\(marker))", &ok)
        }
        check(text.contains("Subprocess.runAsync("), "the reader runs through the one subprocess runner", &ok)
    }

    // MARK: 10 - Phase 6, who it reads for

    private static func checkEachSurfaceAsksOnItsOwn(_ ok: inout Bool) {
        print("\n-- Phase 6: each surface asks on its own --")
        let home = makeHome(script: successScript)
        defer { remove(home) }
        let runner = HeldRunner(answer: exited(stubJSON(home: home.path)))
        var timing = quick
        timing.freshFor = 60
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: timing)
        source.setDemand(.statusItem, true)
        spin { !source.isReading }
        check(source.debugReadsStarted == 1 && source.debugIsWatching,
              "the menu-bar count alone reads once and watches, read \(source.debugReadsStarted)", &ok)
        source.setActive(true)
        spin(for: 0.2)
        check(source.debugReadsStarted == 1, "the page arriving while the read is fresh does not read again", &ok)
        check(source.debugViewers == [.statusItem, .page], "both are seen, got \(source.debugViewers)", &ok)
        source.setActive(false)
        check(source.debugIsWatching && source.debugViewers == [.statusItem],
              "the page going leaves the count watching", &ok)
        source.setDemand(.statusItem, true)
        check(source.debugViewers == [.statusItem], "asking twice is one ask", &ok)
        source.setDemand(.statusItem, false)
        check(!source.debugIsWatching && source.debugViewers.isEmpty, "the last surface going stops the watcher", &ok)
        source.debugFleetChanged()
        spin(for: 0.5)
        check(source.debugReadsStarted == 1 && !source.debugHasSettledReadPending,
              "a change with nothing seen does not read", &ok)

        var stale = quick
        stale.freshFor = 0
        let again = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: stale)
        again.setDemand(.statusItem, true)
        spin { !again.isReading }
        again.setDemand(.home, true)
        spin { !again.isReading }
        check(again.debugReadsStarted == 2, "Home's card arriving after the read went stale reads at once", &ok)
        again.setDemand(.popover, true)
        spin { !again.isReading }
        check(again.debugReadsStarted == 3, "so does the popover opening", &ok)
        for viewer in VegapunkSnapshotSource.Viewer.allCases { again.setDemand(viewer, false) }
        check(!again.debugIsWatching, "every surface gone stops the watcher", &ok)
    }

    private static func checkTheCountAloneKeepsASlowerPace(_ ok: inout Bool) {
        print("\n-- Phase 6: the menu-bar count alone keeps a slower pace --")
        var timing = quick
        timing.freshFor = 60
        timing.ambientSpacing = 30
        check(VegapunkSnapshotSource.spacing(for: [.statusItem], timing: timing) == 30,
              "the count alone keeps the ambient spacing", &ok)
        for viewer in [VegapunkSnapshotSource.Viewer.page, .home, .popover] {
            check(VegapunkSnapshotSource.spacing(for: [viewer], timing: timing) == timing.spacing,
                  "\(viewer) keeps the page's pace", &ok)
            check(VegapunkSnapshotSource.spacing(for: [viewer, .statusItem], timing: timing) == timing.spacing,
                  "\(viewer) with the count keeps the page's pace", &ok)
        }
        check(VegapunkSnapshotSource.Timing().ambientSpacing == 120 && VegapunkSnapshotSource.Timing().spacing == 10,
              "the app's own pace is ten seconds, and two minutes for the count alone", &ok)

        let home = makeHome(script: successScript)
        defer { remove(home) }
        let runner = HeldRunner(answer: exited(stubJSON(home: home.path)))
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: timing)
        source.setDemand(.statusItem, true)
        spin { !source.isReading }
        source.debugFleetChanged()
        spin(for: 0.8)
        check(source.debugReadsStarted == 1 && source.debugHasSettledReadPending,
              "with only the count seen, a change waits out the ambient spacing", &ok)
        // The popover opening while the read is still fresh does not read at
        // once, but the read already waiting is timed again at its pace.
        source.setDemand(.popover, true)
        spin(timeout: 5) { source.debugReadsStarted == 2 && !source.isReading }
        check(source.debugReadsStarted == 2 && !source.debugHasSettledReadPending,
              "opening the popover times the waiting read at the page's pace", &ok)
        // And the other way: the popover closing slows a waiting read again.
        source.debugFleetChanged()
        source.setDemand(.popover, false)
        spin(for: 0.8)
        check(source.debugReadsStarted == 2 && source.debugHasSettledReadPending,
              "closing the popover puts a waiting read back on the slower pace", &ok)
        source.setDemand(.statusItem, false)
        check(!source.debugHasSettledReadPending, "the count going drops the waiting read", &ok)
    }

    // MARK: Helpers

    /// Short bounds, so a suite is quick. The settle stays a real settle.
    static let quick = VegapunkSnapshotSource.Timing(timeout: 20, watchdog: 30, settle: 0.2, spacing: 0, freshFor: 0,
                                                     ambientSpacing: 0)

    static func fullSnapshot() -> VegapunkFleetSnapshot? { decode(fullJSON) }

    static func decode(_ json: String) -> VegapunkFleetSnapshot? {
        try? VegapunkFleetSnapshot.decode(Data(json.utf8))
    }

    static func exited(_ stdout: String, stderr: String = "", status: Int32 = 0) -> SubprocessResult {
        SubprocessResult(outcome: .exited, status: status, stdoutData: Data(stdout.utf8),
                         stderrData: Data(stderr.utf8), duration: 0.1)
    }

    /// A one-task snapshot, as the stub prints it.
    static func stubJSON(home: String) -> String {
        """
        {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z", "fm_home": "\(home)",
         "backlog": {"present": true, "path": "\(home)/data/backlog.md",
                     "records": [{"order": 1, "id": "stub-task", "state": "in_flight", "title": "A stub task"}]},
         "tasks": [{"id": "stub-task", "current_state": {"state": "working"}}]}
        """
    }

    /// The stub for a good run: it insists on `--json`, and reports the
    /// `FM_HOME` it was given and the folder it ran in.
    static let successScript = """
        #!/bin/bash
        [ "$1" = "--json" ] || { echo "expected --json, got $1" >&2; exit 64; }
        cat <<JSON
        {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z", "fm_home": "$FM_HOME",
         "backlog": {"present": true, "path": "$(pwd -P)/data/backlog.md",
                     "records": [{"order": 1, "id": "stub-task", "state": "in_flight", "title": "A stub task"}]},
         "tasks": [{"id": "stub-task", "current_state": {"state": "working"}}]}
        JSON

        """

    /// A scratch firstmate home under the temporary directory, the only place
    /// `ExternalToolGuard` lets a suite run an `fm-*.sh`.
    static func makeHome(script: String?) -> URL {
        let home = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fm-vegapunk-\(UUID().uuidString)")
        let manager = FileManager.default
        for folder in ["bin", "state", "data"] {
            try? manager.createDirectory(at: home.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        write(home, "bin/fm-crew-state.sh", "#!/bin/bash\nexit 0\n")
        if let script { write(home, VegapunkSnapshotSource.scriptPath, script) }
        write(home, "data/backlog.md", "# Backlog\n")
        return home
    }

    static func remove(_ home: URL) {
        try? FileManager.default.removeItem(at: home)
    }

    private static func write(_ home: URL, _ path: String, _ text: String) {
        let url = home.appendingPathComponent(path)
        try? text.write(to: url, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private static func append(_ home: URL, _ path: String, _ text: String) {
        let url = home.appendingPathComponent(path)
        guard let handle = try? FileHandle(forWritingTo: url) else {
            write(home, path, text)
            return
        }
        handle.seekToEndOfFile()
        handle.write(Data(text.utf8))
        try? handle.close()
    }

    /// Turns the main run loop until `condition` holds, or `timeout` passes.
    static func spin(timeout: TimeInterval = 5, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    static func spin(for seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    /// A runner that records each run and answers only when told to - or at
    /// once, with `answer`.
    final class HeldRunner: @unchecked Sendable {
        private let lock = NSLock()
        private var pending: [(DispatchQueue, @Sendable (SubprocessResult) -> Void)] = []
        private var started: [VegapunkSnapshotSource.Invocation] = []
        private let answer: SubprocessResult?

        init(answer: SubprocessResult? = nil) { self.answer = answer }

        var invocations: [VegapunkSnapshotSource.Invocation] {
            lock.lock()
            defer { lock.unlock() }
            return started
        }

        var run: VegapunkSnapshotSource.Runner {
            { [self] invocation, queue, completion in
                lock.lock()
                started.append(invocation)
                pending.append((queue, completion))
                lock.unlock()
                if let answer { queue.async { completion(answer) } }
            }
        }

        /// Answers run `index` (in start order) with `result`.
        func complete(_ index: Int, with result: SubprocessResult) {
            lock.lock()
            let entry = index < pending.count ? pending[index] : nil
            lock.unlock()
            guard let entry else { return }
            let (queue, completion) = entry
            queue.async { completion(result) }
        }
    }

    /// An injectable clock.
    final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Date
        init(_ start: Date) { value = start }
        var read: @Sendable () -> Date {
            { [self] in
                lock.lock()
                defer { lock.unlock() }
                return value
            }
        }
        func advance(_ seconds: TimeInterval) {
            lock.lock()
            value = value.addingTimeInterval(seconds)
            lock.unlock()
        }
    }

    // MARK: Fixtures

    /// What `fm-fleet-snapshot.sh --json` printed for a scratch home: four
    /// crewmates (working, done with a report, parked on an open question,
    /// and one whose state cannot be read although its last event says
    /// working), a live hold, a dated one, an aged one, one waiting on
    /// another task, a plain queued task, a free-form line, and two landings,
    /// one inside the last week. Paths renamed to `/tmp/fm-fixture-home`.
    static let fullJSON = #"""
    {
     "schema": "fm-fleet-snapshot.v1",
     "generated": "2026-12-17T10:00:00Z",
     "fm_home": "/tmp/fm-fixture-home",
     "roots": {"fm_root": "/tmp/fm-fixture-root", "state": "/tmp/fm-fixture-home/state", "data": "/tmp/fm-fixture-home/data", "config": "/tmp/fm-fixture-home/config", "projects": "/tmp/fm-fixture-home/projects"},
     "backlog": {"present": true, "path": "/tmp/fm-fixture-home/data/backlog.md", "records": [
      {"repo": "grand-line", "structured": true, "report_path": null, "completion": {"date": null, "verb": null}, "hold_until": null, "raw": "- [ ] grandline-vegapunk-phase0 - Vegapunk phase 0, the desk https://github.com/example/grand-line/pull/662 (repo: grand-line) (kind: ship) (since 2026-12-17)", "unresolved_blocker_ids": [], "priority": null, "blocked_reason": null, "current_role": "worker", "requires_child_metadata": true, "captain_actionable": false, "local_note": null, "hold_bucket": null, "reported": null, "id": "grandline-vegapunk-phase0", "since": "2026-12-17", "hold_reason": null, "blocked_by": null, "hold_kind": null, "checked": false, "merged": null, "hold_set": null, "links": ["https://github.com/example/grand-line/pull/662"], "title": "Vegapunk phase 0, the desk", "blocked_by_ids": [], "kind": "ship", "body_excerpt": null, "pr_url": "https://github.com/example/grand-line/pull/662", "order": 1, "body_lines": [], "done": null, "hold_age_days": 0, "state": "in_flight"},
      {"hold_reason": null, "blocked_by": null, "since": "2026-12-16", "id": "grandline-energy-scout", "reported": null, "hold_bucket": null, "title": "Energy scout", "links": [], "hold_set": null, "merged": null, "checked": false, "hold_kind": null, "done": null, "body_lines": [], "order": 2, "pr_url": null, "kind": "scout", "body_excerpt": null, "blocked_by_ids": [], "state": "in_flight", "hold_age_days": 1, "structured": true, "repo": "grand-line", "hold_until": null, "completion": {"date": null, "verb": null}, "report_path": "data/grandline-energy-scout/report.md", "current_role": "worker", "raw": "- [ ] grandline-energy-scout - Energy scout data/grandline-energy-scout/report.md (repo: grand-line) (kind: scout) (since 2026-12-16)", "unresolved_blocker_ids": [], "priority": null, "blocked_reason": null, "local_note": null, "captain_actionable": false, "requires_child_metadata": true},
      {"hold_bucket": null, "blocked_by": null, "hold_reason": null, "since": "2026-12-15", "id": "grandline-lock-fix", "reported": null, "checked": false, "merged": null, "hold_kind": null, "title": "Lock screen fix", "links": [], "hold_set": null, "pr_url": null, "order": 3, "body_excerpt": null, "kind": "ship", "blocked_by_ids": [], "done": null, "body_lines": [], "hold_age_days": 2, "state": "in_flight", "structured": true, "repo": "grand-line", "completion": {"date": null, "verb": null}, "hold_until": null, "report_path": null, "current_role": "worker", "blocked_reason": null, "unresolved_blocker_ids": [], "raw": "- [ ] grandline-lock-fix - Lock screen fix (repo: grand-line) (kind: ship) (since 2026-12-15)", "priority": null, "captain_actionable": false, "requires_child_metadata": true, "local_note": null},
      {"completion": {"date": null, "verb": null}, "hold_until": null, "report_path": null, "structured": true, "repo": "grand-line", "captain_actionable": false, "requires_child_metadata": true, "local_note": null, "current_role": "worker", "raw": "- [ ] grandline-unknown-lane - Lane whose state cannot be read (repo: grand-line) (kind: ship) (since 2026-12-15)", "unresolved_blocker_ids": [], "priority": null, "blocked_reason": null, "merged": null, "checked": false, "hold_kind": null, "title": "Lane whose state cannot be read", "links": [], "hold_set": null, "hold_bucket": null, "hold_reason": null, "blocked_by": null, "since": "2026-12-15", "reported": null, "id": "grandline-unknown-lane", "hold_age_days": 2, "state": "in_flight", "order": 4, "pr_url": null, "body_excerpt": null, "kind": "ship", "blocked_by_ids": [], "done": null, "body_lines": []},
      {"repo": "grand-line", "structured": true, "report_path": null, "completion": {"verb": null, "date": null}, "hold_until": null, "raw": "- [ ] grandline-palette-call - Pick the palette for the lock screen (repo: grand-line) (kind: captain) (hold: Pick A or B for the palette. A keeps the blue hour, B goes warm.) (hold-kind: captain)", "unresolved_blocker_ids": [], "priority": null, "blocked_reason": null, "current_role": "queued", "local_note": null, "requires_child_metadata": false, "captain_actionable": true, "id": "grandline-palette-call", "reported": null, "since": null, "blocked_by": null, "hold_reason": "Pick A or B for the palette. A keeps the blue hour, B goes warm.", "hold_bucket": "live", "links": [], "hold_set": "2026-12-16T09:00:00Z", "title": "Pick the palette for the lock screen", "hold_kind": "captain", "merged": null, "checked": false, "body_lines": ["Captain hold set: 2026-12-16T09:00:00Z"], "done": null, "blocked_by_ids": [], "kind": "captain", "body_excerpt": "Captain hold set: 2026-12-16T09:00:00Z", "order": 5, "pr_url": null, "state": "queued", "hold_age_days": 1},
      {"hold_bucket": "dated", "blocked_by": null, "hold_reason": "revisit once the Developer ID lands", "since": null, "reported": null, "id": "grandline-widget-call", "merged": null, "checked": false, "hold_kind": "captain", "title": "Ship the widget after signing", "hold_set": "2026-12-10T09:00:00Z", "links": [], "pr_url": null, "order": 6, "kind": "ship", "body_excerpt": "Captain hold set: 2026-12-10T09:00:00Z", "blocked_by_ids": [], "done": null, "body_lines": ["Captain hold set: 2026-12-10T09:00:00Z"], "hold_age_days": 7, "state": "queued", "structured": true, "repo": "grand-line", "hold_until": "2026-12-20", "completion": {"verb": null, "date": null}, "report_path": null, "current_role": "queued", "unresolved_blocker_ids": [], "raw": "- [ ] grandline-widget-call - Ship the widget after signing (repo: grand-line) (kind: ship) (hold: revisit once the Developer ID lands) (hold-kind: captain) (hold-until: 2026-12-20)", "priority": null, "blocked_reason": null, "captain_actionable": false, "requires_child_metadata": false, "local_note": null},
      {"state": "queued", "hold_age_days": 46, "body_lines": ["Captain hold set: 2026-11-01T09:00:00Z"], "done": null, "kind": "captain", "body_excerpt": "Captain hold set: 2026-11-01T09:00:00Z", "pr_url": null, "order": 7, "blocked_by_ids": [], "title": "An old undated call", "links": [], "hold_set": "2026-11-01T09:00:00Z", "merged": null, "checked": false, "hold_kind": "captain", "blocked_by": null, "hold_reason": "choose a route", "id": "grandline-old-call", "reported": null, "since": null, "hold_bucket": "aged", "local_note": null, "requires_child_metadata": false, "captain_actionable": false, "priority": null, "unresolved_blocker_ids": [], "raw": "- [ ] grandline-old-call - An old undated call (repo: grand-line) (kind: captain) (hold: choose a route) (hold-kind: captain)", "blocked_reason": null, "current_role": "queued", "hold_until": null, "completion": {"date": null, "verb": null}, "report_path": null, "structured": true, "repo": "grand-line"},
      {"hold_bucket": "blocked", "reported": null, "id": "grandline-gated-call", "since": null, "blocked_by": "grandline-lock-fix", "hold_reason": "confirm the lock fix first", "hold_kind": "captain", "checked": false, "merged": null, "links": [], "hold_set": "2026-12-16T09:00:00Z", "title": "Gated on the lock fix", "blocked_by_ids": ["grandline-lock-fix"], "body_excerpt": "Captain hold set: 2026-12-16T09:00:00Z", "kind": "captain", "pr_url": null, "order": 8, "body_lines": ["Captain hold set: 2026-12-16T09:00:00Z"], "done": null, "hold_age_days": 1, "state": "queued", "repo": "grand-line", "structured": true, "report_path": null, "hold_until": null, "completion": {"date": null, "verb": null}, "raw": "- [ ] grandline-gated-call - Gated on the lock fix blocked-by: grandline-lock-fix (repo: grand-line) (kind: captain) (hold: confirm the lock fix first) (hold-kind: captain)", "unresolved_blocker_ids": ["grandline-lock-fix"], "priority": null, "blocked_reason": null, "current_role": "queued", "requires_child_metadata": false, "captain_actionable": false, "local_note": null},
      {"hold_bucket": null, "since": "2026-12-14", "reported": null, "id": "grandline-next-feature", "blocked_by": null, "hold_reason": null, "hold_kind": null, "checked": false, "merged": null, "hold_set": null, "links": [], "title": "Next feature, not started", "blocked_by_ids": [], "pr_url": null, "order": 9, "body_excerpt": null, "kind": "ship", "done": null, "body_lines": [], "hold_age_days": 3, "state": "queued", "repo": "grand-line", "structured": true, "report_path": null, "hold_until": null, "completion": {"verb": null, "date": null}, "current_role": "queued", "priority": "2", "unresolved_blocker_ids": [], "raw": "- [ ] grandline-next-feature - Next feature, not started (repo: grand-line) (kind: ship) (priority: 2) (since 2026-12-14)", "blocked_reason": null, "captain_actionable": false, "requires_child_metadata": false, "local_note": null},
      {"state": "queued", "raw": "free-form handoff note", "id": null, "body_lines": [], "body_excerpt": null, "structured": false, "order": 10},
      {"structured": true, "repo": "grand-line", "hold_until": null, "completion": {"date": "2026-12-16", "verb": "merged"}, "report_path": null, "unresolved_blocker_ids": [], "blocked_reason": null, "raw": "- [x] grandline-whiteboard-sync - Whiteboard config sync https://github.com/example/grand-line/pull/660 (repo: grand-line) (kind: ship) (merged 2026-12-16)", "priority": null, "current_role": "done", "requires_child_metadata": false, "captain_actionable": false, "local_note": null, "hold_bucket": null, "hold_reason": null, "blocked_by": null, "id": "grandline-whiteboard-sync", "reported": null, "since": null, "checked": true, "merged": "2026-12-16", "hold_kind": null, "title": "Whiteboard config sync", "hold_set": null, "links": ["https://github.com/example/grand-line/pull/660"], "kind": "ship", "body_excerpt": null, "order": 11, "pr_url": "https://github.com/example/grand-line/pull/660", "blocked_by_ids": [], "body_lines": [], "done": null, "hold_age_days": null, "state": "done"},
      {"local_note": null, "requires_child_metadata": false, "captain_actionable": false, "unresolved_blocker_ids": [], "blocked_reason": null, "raw": "- [x] grandline-old-landing - An older landing https://github.com/example/grand-line/pull/500 (repo: grand-line) (kind: ship) (merged 2026-11-01)", "priority": null, "current_role": "done", "report_path": null, "hold_until": null, "completion": {"date": "2026-11-01", "verb": "merged"}, "repo": "grand-line", "structured": true, "state": "done", "hold_age_days": null, "body_lines": [], "done": null, "blocked_by_ids": [], "body_excerpt": null, "kind": "ship", "order": 12, "pr_url": "https://github.com/example/grand-line/pull/500", "hold_set": null, "links": ["https://github.com/example/grand-line/pull/500"], "title": "An older landing", "hold_kind": null, "merged": "2026-11-01", "checked": true, "id": "grandline-old-landing", "reported": null, "since": null, "hold_reason": null, "blocked_by": null, "hold_bucket": null}
     ]},
     "tasks": [
      {
       "id": "grandline-energy-scout",
       "kind": "scout",
       "harness": "claude",
       "mode": "scout",
       "yolo": "off",
       "branch": null,
       "project": "grand-line",
       "spawn_gen": null,
       "backend": "tmux",
       "remote": null,
       "paths": {"meta": {"path": "/tmp/fm-fixture-home/state/grandline-energy-scout.meta", "present": true}, "status_log": {"path": "/tmp/fm-fixture-home/state/grandline-energy-scout.status", "present": true, "kind": "event_history", "last_event": {"state": "done", "note": "report ready", "raw": "done [at=1797480000]: report ready", "age_seconds": 21600}}, "worktree": {"path": "/tmp/fm-fixture-home/projects/gl2", "present": true}, "home": {"path": null, "present": false}, "report": {"path": "/tmp/fm-fixture-home/data/grandline-energy-scout/report.md", "present": true}},
       "secondmate_projects": [],
       "current_state": {"state": "done", "source": "status-log", "detail": "report ready", "raw": "state: done \u00b7 source: status-log \u00b7 report ready", "observed_at": "2026-12-17T10:00:00Z", "freshness": "fresh"},
       "endpoint": {"target": "firstmate:fm-grandline-energy-scout", "exists": true, "agent_alive": "not_checked", "status": "unknown", "observed_at": "2026-12-17T10:00:00Z", "freshness": "fresh"},
       "pr": {"url": null, "source": "absent", "head": null},
       "hints": {"pending_decision": false, "blocked_event": false, "open_decisions": [], "scout_report_present": true, "last_event_text": "done [at=1797480000]: report ready"},
       "actions": {"watch": "bin/fm-peek.sh fm-grandline-energy-scout", "steer": "bin/fm-send.sh fm-grandline-energy-scout '<instruction>'", "return_channel_note": null},
       "backlog": {"hold_reason": null, "blocked_by": null, "since": "2026-12-16", "id": "grandline-energy-scout", "reported": null, "hold_bucket": null, "title": "Energy scout", "links": [], "hold_set": null, "merged": null, "checked": false, "hold_kind": null, "done": null, "body_lines": [], "order": 2, "pr_url": null, "kind": "scout", "body_excerpt": null, "blocked_by_ids": [], "state": "in_flight", "hold_age_days": 1, "structured": true, "repo": "grand-line", "hold_until": null, "completion": {"date": null, "verb": null}, "report_path": "data/grandline-energy-scout/report.md", "current_role": "worker", "raw": "- [ ] grandline-energy-scout - Energy scout data/grandline-energy-scout/report.md (repo: grand-line) (kind: scout) (since 2026-12-16)", "unresolved_blocker_ids": [], "priority": null, "blocked_reason": null, "local_note": null, "captain_actionable": false, "requires_child_metadata": true}
      },
      {
       "id": "grandline-lock-fix",
       "kind": "ship",
       "harness": "claude",
       "mode": "ship",
       "yolo": "off",
       "branch": null,
       "project": "grand-line",
       "spawn_gen": null,
       "backend": "tmux",
       "remote": null,
       "paths": {"meta": {"path": "/tmp/fm-fixture-home/state/grandline-lock-fix.meta", "present": true}, "status_log": {"path": "/tmp/fm-fixture-home/state/grandline-lock-fix.status", "present": true, "kind": "event_history", "last_event": {"state": "needs-decision", "note": "Should the lock screen say Locked or Grand Line is locked?", "raw": "needs-decision [key=lock-copy] [at=1797480000]: Should the lock screen say Locked or Grand Line is locked?", "age_seconds": 21600}}, "worktree": {"path": "/tmp/fm-fixture-home/projects/gl3", "present": true}, "home": {"path": null, "present": false}, "report": {"path": "/tmp/fm-fixture-home/data/grandline-lock-fix/report.md", "present": false}},
       "secondmate_projects": [],
       "current_state": {"state": "parked", "source": "status-log", "detail": "Should the lock screen say Locked or Grand Line is locked?", "raw": "state: parked \u00b7 source: status-log \u00b7 Should the lock screen say Locked or Grand Line is locked?", "observed_at": "2026-12-17T10:00:00Z", "freshness": "fresh"},
       "endpoint": {"target": "firstmate:fm-grandline-lock-fix", "exists": true, "agent_alive": "not_checked", "status": "unknown", "observed_at": "2026-12-17T10:00:00Z", "freshness": "fresh"},
       "pr": {"url": null, "source": "absent", "head": null},
       "hints": {"pending_decision": true, "blocked_event": false, "open_decisions": [{"key": "lock-copy", "verb": "needs-decision", "summary": "Should the lock screen say Locked or Grand Line is locked?"}], "scout_report_present": false, "last_event_text": "needs-decision [key=lock-copy] [at=1797480000]: Should the lock screen say Locked or Grand Line is locked?"},
       "actions": {"watch": "bin/fm-peek.sh fm-grandline-lock-fix", "steer": "bin/fm-send.sh fm-grandline-lock-fix '<instruction>'", "return_channel_note": null},
       "backlog": {"hold_bucket": null, "blocked_by": null, "hold_reason": null, "since": "2026-12-15", "id": "grandline-lock-fix", "reported": null, "checked": false, "merged": null, "hold_kind": null, "title": "Lock screen fix", "links": [], "hold_set": null, "pr_url": null, "order": 3, "body_excerpt": null, "kind": "ship", "blocked_by_ids": [], "done": null, "body_lines": [], "hold_age_days": 2, "state": "in_flight", "structured": true, "repo": "grand-line", "completion": {"date": null, "verb": null}, "hold_until": null, "report_path": null, "current_role": "worker", "blocked_reason": null, "unresolved_blocker_ids": [], "raw": "- [ ] grandline-lock-fix - Lock screen fix (repo: grand-line) (kind: ship) (since 2026-12-15)", "priority": null, "captain_actionable": false, "requires_child_metadata": true, "local_note": null}
      },
      {
       "id": "grandline-unknown-lane",
       "kind": "ship",
       "harness": "codex",
       "mode": "ship",
       "yolo": "",
       "branch": null,
       "project": "grand-line",
       "spawn_gen": null,
       "backend": "cmux",
       "remote": null,
       "paths": {"meta": {"path": "/tmp/fm-fixture-home/state/grandline-unknown-lane.meta", "present": true}, "status_log": {"path": "/tmp/fm-fixture-home/state/grandline-unknown-lane.status", "present": true, "kind": "event_history", "last_event": {"state": "working", "note": "started", "raw": "working [at=1797470000]: started", "age_seconds": 31600}}, "worktree": {"path": "/tmp/fm-fixture-home/projects/missing", "present": false}, "home": {"path": null, "present": false}, "report": {"path": "/tmp/fm-fixture-home/data/grandline-unknown-lane/report.md", "present": false}},
       "secondmate_projects": [],
       "current_state": {"state": "unknown", "source": "none", "detail": "worktree gone (torn down?)", "raw": "state: unknown \u00b7 source: none \u00b7 worktree gone (torn down?)", "observed_at": "2026-12-17T10:00:00Z", "freshness": "fresh"},
       "endpoint": {"target": "workspace:surface", "exists": false, "agent_alive": "not_checked", "status": "absent", "observed_at": "2026-12-17T10:00:00Z", "freshness": "fresh"},
       "pr": {"url": null, "source": "absent", "head": null},
       "hints": {"pending_decision": false, "blocked_event": false, "open_decisions": [], "scout_report_present": false, "last_event_text": "working [at=1797470000]: started"},
       "actions": {"watch": "bin/fm-peek.sh fm-grandline-unknown-lane", "steer": "bin/fm-send.sh fm-grandline-unknown-lane '<instruction>'", "return_channel_note": null},
       "backlog": {"completion": {"date": null, "verb": null}, "hold_until": null, "report_path": null, "structured": true, "repo": "grand-line", "captain_actionable": false, "requires_child_metadata": true, "local_note": null, "current_role": "worker", "raw": "- [ ] grandline-unknown-lane - Lane whose state cannot be read (repo: grand-line) (kind: ship) (since 2026-12-15)", "unresolved_blocker_ids": [], "priority": null, "blocked_reason": null, "merged": null, "checked": false, "hold_kind": null, "title": "Lane whose state cannot be read", "links": [], "hold_set": null, "hold_bucket": null, "hold_reason": null, "blocked_by": null, "since": "2026-12-15", "reported": null, "id": "grandline-unknown-lane", "hold_age_days": 2, "state": "in_flight", "order": 4, "pr_url": null, "body_excerpt": null, "kind": "ship", "blocked_by_ids": [], "done": null, "body_lines": []}
      },
      {
       "id": "grandline-vegapunk-phase0",
       "kind": "ship",
       "harness": "claude",
       "mode": "ship",
       "yolo": "off",
       "branch": null,
       "project": "grand-line",
       "spawn_gen": null,
       "backend": "tmux",
       "remote": null,
       "paths": {"meta": {"path": "/tmp/fm-fixture-home/state/grandline-vegapunk-phase0.meta", "present": true}, "status_log": {"path": "/tmp/fm-fixture-home/state/grandline-vegapunk-phase0.status", "present": true, "kind": "event_history", "last_event": {"state": "working", "note": "setup done", "raw": "working [at=1797480000]: setup done", "age_seconds": 21600}}, "worktree": {"path": "/tmp/fm-fixture-home/projects/gl1", "present": true}, "home": {"path": null, "present": false}, "report": {"path": "/tmp/fm-fixture-home/data/grandline-vegapunk-phase0/report.md", "present": false}},
       "secondmate_projects": [],
       "current_state": {"state": "working", "source": "pane", "detail": "harness busy (claude-hook)", "raw": "state: working \u00b7 source: pane \u00b7 harness busy (claude-hook)", "observed_at": "2026-12-17T10:00:00Z", "freshness": "fresh"},
       "endpoint": {"target": "firstmate:fm-grandline-vegapunk-phase0", "exists": true, "agent_alive": "not_checked", "status": "unknown", "observed_at": "2026-12-17T10:00:00Z", "freshness": "fresh"},
       "pr": {"url": "https://github.com/example/grand-line/pull/662", "source": "meta", "head": null},
       "hints": {"pending_decision": false, "blocked_event": false, "open_decisions": [], "scout_report_present": false, "last_event_text": "working [at=1797480000]: setup done"},
       "actions": {"watch": "bin/fm-peek.sh fm-grandline-vegapunk-phase0", "steer": "bin/fm-send.sh fm-grandline-vegapunk-phase0 '<instruction>'", "return_channel_note": null},
       "backlog": {"repo": "grand-line", "structured": true, "report_path": null, "completion": {"date": null, "verb": null}, "hold_until": null, "raw": "- [ ] grandline-vegapunk-phase0 - Vegapunk phase 0, the desk https://github.com/example/grand-line/pull/662 (repo: grand-line) (kind: ship) (since 2026-12-17)", "unresolved_blocker_ids": [], "priority": null, "blocked_reason": null, "current_role": "worker", "requires_child_metadata": true, "captain_actionable": false, "local_note": null, "hold_bucket": null, "reported": null, "id": "grandline-vegapunk-phase0", "since": "2026-12-17", "hold_reason": null, "blocked_by": null, "hold_kind": null, "checked": false, "merged": null, "hold_set": null, "links": ["https://github.com/example/grand-line/pull/662"], "title": "Vegapunk phase 0, the desk", "blocked_by_ids": [], "kind": "ship", "body_excerpt": null, "pr_url": "https://github.com/example/grand-line/pull/662", "order": 1, "body_lines": [], "done": null, "hold_age_days": 0, "state": "in_flight"}
      }
     ],
     "main_inventory": {"valid": false, "reason": "unstructured current backlog row", "orphan_in_flight": [], "unstructured_current_count": 1},
     "contributions": {"known": 3, "checked": 0, "counts": {"captain": 0, "fleet": 3, "maintainer": 0, "nobody": 0}, "unmeasured": 0, "complete": false, "proven_clear": false, "stale_verdicts": 0, "missing_verdicts": 0, "unreadable_records": 0, "valid_until": 900, "captain": [], "captain_omitted": 0},
     "scout_reports": [{"id": "grandline-energy-scout", "path": "/tmp/fm-fixture-home/data/grandline-energy-scout/report.md", "kind": "scout"}],
     "secondmate_current": {"registry": {"present": false, "available": true, "complete": true, "reason": null, "provenance": "registered-table", "path": "/tmp/fm-fixture-home/data/secondmates.md", "freshness": {"status": "fresh", "observed_at": "2026-12-17T10:00:00Z"}, "records": [], "input_truncated": false, "records_truncated": false, "reasons": [], "lines_in_window": 0, "records_in_window": 0}, "records": [], "total_registered": 0, "total": 0, "shown": 0, "truncated": 0},
     "secondmate_landed": {"records": [], "truncated": [], "unreadable": [], "partial": []},
     "secondmate_guidance": {"note": "For kind=secondmate, bearings selects validated structured state from that registered home; parent events and bounded terminal evidence are fallback-only supplements and never current-state authority."}
    }
    """#

    /// The same script on a home with an empty backlog and no crew.
    static let emptyJSON = #"""
    {
     "schema": "fm-fleet-snapshot.v1",
     "generated": "2026-12-17T10:00:00Z",
     "fm_home": "/tmp/fm-fixture-home",
     "roots": {"fm_root": "/tmp/fm-fixture-root", "state": "/tmp/fm-fixture-home/state", "data": "/tmp/fm-fixture-home/data", "config": "/tmp/fm-fixture-home/config", "projects": "/tmp/fm-fixture-home/projects"},
     "backlog": {"path": "/tmp/fm-fixture-home/data/backlog.md", "present": false, "records": [
     ]},
     "tasks": [
     ],
     "main_inventory": {"valid": true, "reason": null, "orphan_in_flight": [], "unstructured_current_count": 0},
     "contributions": {"known": 0, "checked": 0, "counts": {"captain": 0, "fleet": 0, "maintainer": 0, "nobody": 0}, "unmeasured": 0, "complete": false, "proven_clear": false, "stale_verdicts": 0, "missing_verdicts": 0, "unreadable_records": 1, "valid_until": 900, "captain": [], "captain_omitted": 0},
     "scout_reports": [],
     "secondmate_current": {"registry": {"present": false, "available": true, "complete": true, "reason": null, "provenance": "registered-table", "path": "/tmp/fm-fixture-home/data/secondmates.md", "freshness": {"status": "fresh", "observed_at": "2026-12-17T10:00:00Z"}, "records": [], "input_truncated": false, "records_truncated": false, "reasons": [], "lines_in_window": 0, "records_in_window": 0}, "records": [], "total_registered": 0, "total": 0, "shown": 0, "truncated": 0},
     "secondmate_landed": {"records": [], "truncated": [], "unreadable": [], "partial": []},
     "secondmate_guidance": {"note": "For kind=secondmate, bearings selects validated structured state from that registered home; parent events and bounded terminal evidence are fallback-only supplements and never current-state authority."}
    }
    """#
}

#endif
