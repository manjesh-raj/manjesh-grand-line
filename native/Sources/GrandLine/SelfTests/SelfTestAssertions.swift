// Grand Line - native macOS app.
//
// P7 of full review #3: the one place a self-test records a check.
//
// # What this replaces
//
// Measured before it existed: **93 hand-rolled `check`/`fail` helpers across 84
// of the 158 files in this directory**, in 13 distinct signatures and 16
// distinct bodies. This project applied "one component, not N copies"
// relentlessly to the UI - `HelmButton`, `ToolRowLayout`, `HelmCard`, each with
// a source guard - and never once to its own test harness.
//
// Two of those signatures took their arguments in the **opposite order** from
// the other eleven (`check(_ name: String, _ condition: Bool)` and
// `fail(_ ok: inout Bool, _ message: String)`), so `check(a, b)` meant
// different things in different files - which is exactly the kind of thing that
// reads fine in review and produces a check nobody notices is backwards.
//
// The 16 bodies also printed four different prefixes (`FAIL:`, ` FAIL `,
// ` FAIL: `, `[host-store-test] FAIL:`), so a full run's output was
// inconsistent about the one line a reader is scanning for.
//
// # The two shapes, and why there are two
//
// The suites accumulate a verdict in one of two ways, and both are legitimate:
//
//   * a `var ok = true` that a check sets false (44 of the 88 bodies), read by
//     `run()`'s `return ok`;
//   * a `var failures: [String]` that a check appends to (34), where the case
//     returns the list so the caller can print every failure together.
//
// Both are served here. Nothing is asked to change its accumulator.
//
// # How a suite uses it
//
// The `inout Bool` shape needs **no call-site change at all**: the two free
// functions below have exactly the signature the dominant hand-rolled helpers
// had, so deleting a local `private static func check(_:_:_:)` leaves every
// existing `check(cond, "msg", &ok)` resolving here instead.
//
// A nested helper that captures a local `ok` cannot be replaced by a free
// function (it has nothing to capture), and a helper that prints on *success*
// or accumulates into an array is doing something the free functions do not.
// Those keep their declaration and **delegate their body** to
// `SelfTestAssertions`, which is what puts the format in one place.
//
// `E2ETestingPolicySelfTest.checkSuitesUseTheSharedAssertions` is the guard: a
// `check`/`fail` helper in this directory must delegate here rather than
// reimplement the three lines. It bans a *copy*, not a thin adapter - which is
// the distinction that matters, since an adapter is the only way to serve a
// captured accumulator.
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import Foundation

enum SelfTestAssertions {

    /// The one failure line. Every suite's failures read the same way, so a
    /// full run's output can be scanned for a single token.
    static let failurePrefix = "  FAIL "

    /// The one pass line, for the suites that narrate every check rather than
    /// only the failures.
    static let passPrefix = "  OK   "

    static func reportFailure(_ message: String) {
        print("\(failurePrefix)\(message)")
    }

    static func reportPass(_ message: String) {
        print("\(passPrefix)\(message)")
    }

    // MARK: Counting checks (TEST-09)

    // Review #1's TEST-09, paired with R2-PROC-06: a suite's PASS line was its
    // exit status and nothing else, so a suite whose cases had quietly stopped
    // running read exactly like one that ran three hundred checks. Every check
    // recorded through this type is counted, and the count is printed once as
    // the process exits, for `run-all-tests.sh` to put on the PASS line.
    //
    // The count covers checks recorded here, which is every `check`/`fail`
    // and every helper delegating to them. A suite that keeps its own failure
    // list without recording through this type counts as zero, and the runner
    // shows no count for it rather than a wrong one.

    /// The line the runner reads. Changing it means changing the runner.
    static let checkCountPrefix = "SelfTestAssertions: checks recorded "

    private static let countLock = NSLock()
    private static var checksRecorded = 0
    private static var checksFailed = 0

    private static func count(passed: Bool) {
        countLock.lock()
        checksRecorded += 1
        if !passed { checksFailed += 1 }
        countLock.unlock()
    }

    /// `(recorded, failed)` so far in this process.
    static var checkCount: (recorded: Int, failed: Int) {
        countLock.lock(); defer { countLock.unlock() }
        return (checksRecorded, checksFailed)
    }

    /// Prints the count when the process exits, which every suite does by
    /// `exit(...)` from `main.swift`. Armed once, from the redirect block.
    static func armCheckCount() {
        atexit {
            let count = SelfTestAssertions.checkCount
            print("\(SelfTestAssertions.checkCountPrefix)\(count.recorded) failed \(count.failed)")
            SelfTestAssertions.reportKnownFailures()
            fflush(stdout)
        }
    }

    // MARK: Known failures on a newer macOS (FA-P-01)

    // FA-P-01 of the 2026-12-23 review: the dev Mac runs a newer macOS than
    // CI, and two window-backed suites failed on a clean tree there. One was a
    // test artefact and was fixed. The other was a real defect, tracked and
    // out of scope where it was found (FA-UI-02's toolbar overlap, recorded
    // here until its own fix landed), and a suite that is always red locally
    // trains everyone to ignore red.
    //
    // So such a check is recorded as known on that macOS, with the finding
    // that tracks it. It is never deleted, and it is never quiet:
    //
    //   * on that macOS and later, a failure prints a `KNOWN FAIL` line naming
    //     the finding and does not fail the suite, and the runner shows the
    //     count on the suite's PASS line;
    //   * on an older macOS (CI's blocking lanes) it is an ordinary check, so a
    //     regression there still fails the run;
    //   * when it stops failing on that macOS, the exit line says so, which is
    //     the cue to delete the entry.

    /// A check that fails on a newer macOS for a reason that is real and
    /// tracked elsewhere.
    struct KnownFailure: Hashable {
        /// The finding that tracks it, for example `FA-UI-02`.
        let id: String
        /// The first macOS major version it fails on.
        let fromMacOS: Int
        /// Why it fails there, in one sentence.
        let reason: String

        var appliesHere: Bool {
            ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= fromMacOS
        }
    }

    /// The line a known failure prints, which the runner counts.
    static let knownFailurePrefix = "  KNOWN FAIL "

    private static var knownFailuresSeen: [KnownFailure: Int] = [:]

    /// Records `condition` as a check that is known to fail on `known`'s macOS
    /// and later, and as an ordinary check anywhere else.
    static func record(_ condition: Bool, _ message: String, knownOn known: KnownFailure, _ ok: inout Bool) {
        guard known.appliesHere else {
            record(condition, message, &ok)
            return
        }
        count(passed: true)
        countLock.lock()
        knownFailuresSeen[known, default: 0] += condition ? 0 : 1
        countLock.unlock()
        guard !condition else { return }
        print("\(knownFailurePrefix)[\(known.id), macOS \(known.fromMacOS) and later] \(message)")
    }

    /// One line per known failure this process met: how often it failed, or
    /// that it no longer does.
    private static func reportKnownFailures() {
        countLock.lock(); let seen = knownFailuresSeen; countLock.unlock()
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        for (known, failures) in seen.sorted(by: { $0.key.id < $1.key.id }) {
            if failures > 0 {
                print("SelfTestAssertions: known failure \(known.id) failed \(failures) times on macOS \(major): "
                      + known.reason)
            } else {
                print("SelfTestAssertions: known failure \(known.id) did not fail on macOS \(major). "
                      + "If it is fixed, delete its entry.")
            }
        }
    }

    // MARK: The `var ok = true` accumulator

    /// Records `condition`, printing and clearing `ok` when it does not hold.
    static func record(_ condition: Bool, _ message: String, _ ok: inout Bool) {
        count(passed: condition)
        guard !condition else { return }
        reportFailure(message)
        ok = false
    }

    /// An unconditional failure - the `fail(...)` half of the pair.
    static func recordFailure(_ message: String, _ ok: inout Bool) {
        count(passed: false)
        reportFailure(message)
        ok = false
    }

    /// Records `condition` and narrates the pass as well as the failure, for a
    /// suite whose output is a per-check list rather than a verdict.
    static func recordNarrated(_ condition: Bool, _ message: String, _ ok: inout Bool) {
        count(passed: condition)
        if condition {
            reportPass(message)
        } else {
            reportFailure(message)
            ok = false
        }
    }

    // MARK: The `var failures: [String]` accumulator

    /// Records `condition` into a failure list, which the caller prints or
    /// returns as a whole.
    static func record(_ condition: Bool, _ message: String, into failures: inout [String]) {
        count(passed: condition)
        guard !condition else { return }
        failures.append(message)
    }

    /// The same, narrating each check as it goes.
    static func recordNarrated(_ condition: Bool, _ message: String,
                               into failures: inout [String]) {
        count(passed: condition)
        if condition {
            reportPass(message)
        } else {
            reportFailure(message)
            failures.append(message)
        }
    }
}

// MARK: Free functions - the zero-migration shape

// These exist so a suite can delete its local helper and change nothing else:
// the signatures are byte-for-byte what the two dominant hand-rolled helpers
// had. A file that still declares its own shadows these, so a migration can be
// done one file at a time without a flag day.

func check(_ condition: Bool, _ message: String, _ ok: inout Bool) {
    SelfTestAssertions.record(condition, message, &ok)
}

func fail(_ message: String, _ ok: inout Bool) {
    SelfTestAssertions.recordFailure(message, &ok)
}

#endif
