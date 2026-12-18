// Grand Line - native macOS app.
//
// Vegapunk, Phase 1: the drafts store, headless
// (`FM_RUN_VEGAPUNK_STORE_TESTS`). Every case points the store at its own
// scratch folder.
//
// What it pins:
//
//  1. **A draft survives a relaunch**: kept, read back by a new store on the
//     same file, private (0600 in a 0700 folder), and only for the question
//     it was kept for.
//  2. **An empty draft is no draft**, and a sent call's draft goes.
//  3. **GL-01**: a file from another build (missing keys) still reads, an
//     undecodable file is copied aside before the next write, and one that
//     can be neither decoded nor copied is never written over.
//  4. **GL-35**: a draft untouched for 30 days goes, and at most 200 stay.
//  5. **The redirect**: a store built with no folder in a self-test process
//     lands in the suite's scratch root, never the captain's.
//  6. **The picks a card reads back** drop any that no longer fit.
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import Foundation

enum VegapunkStoreSelfTest {

    static func run() -> Bool {
        var ok = true
        for each in [checkADraftSurvivesARelaunch, checkEmptyAndSent, checkAnOlderFileStillReads,
                     checkAnUndecodableFileIsCopiedAside, checkAnUnreadableFileIsNeverWrittenOver,
                     checkPruning, checkTheRedirect, checkThePicksACardReadsBack] {
            var caseOK = true
            each(&caseOK)
            ok = ok && caseOK
        }
        print(ok ? "VegapunkStoreSelfTest: all checks passed" : "VegapunkStoreSelfTest: FAILED")
        return ok
    }

    private static func scratch() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fm-vegapunk-drafts-\(UUID().uuidString)", isDirectory: true)
    }

    private static func mode(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
    }

    private static func octal(_ mode: Int?) -> String {
        mode.map { "0" + String($0, radix: 8) } ?? "unreadable"
    }

    private static let key = "call:grandline-palette-call"
    private static let digest = "0123456789abcdef01234567"

    // MARK: 1 - a draft survives a relaunch

    private static func checkADraftSurvivesARelaunch(_ ok: inout Bool) {
        print("\n-- a draft survives a relaunch --")
        let folder = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = VegapunkDraftStore(directory: folder)
        check(store.loadStatus == .clean && store.file.drafts.isEmpty
                && !FileManager.default.fileExists(atPath: store.url.path),
              "no file is no drafts, and nothing is written until something is kept", &ok)
        store.save(VegapunkDraft(picks: ["0": 1, "1": -1], reply: "try teal", question: digest), for: key)
        check(FileManager.default.fileExists(atPath: store.url.path), "keeping a draft writes the file", &ok)
        check(mode(store.url) == SensitiveFile.fileMode && mode(folder) == SensitiveFile.directoryMode,
              "the file is private: \(octal(mode(store.url))) in a folder of \(octal(mode(folder)))", &ok)

        let relaunched = VegapunkDraftStore(directory: folder)
        let back = relaunched.draft(for: key, question: digest)
        check(back?.picks == ["0": 1, "1": -1] && back?.reply == "try teal",
              "a new store reads it back: \(String(describing: back))", &ok)
        check(relaunched.draft(for: key, question: "a-different-question") == nil,
              "and never lays it over a different question", &ok)
        check(relaunched.draft(for: "call:another-call", question: digest) == nil, "or over another call", &ok)
    }

    // MARK: 2 - empty and sent

    private static func checkEmptyAndSent(_ ok: inout Bool) {
        print("\n-- an empty draft is no draft, and a sent call's draft goes --")
        let folder = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = VegapunkDraftStore(directory: folder)
        store.save(VegapunkDraft(reply: "  \n ", question: digest), for: key)
        check(!FileManager.default.fileExists(atPath: store.url.path), "blank words are not kept", &ok)
        store.save(VegapunkDraft(reply: "ship it", question: digest), for: key)
        store.save(VegapunkDraft(reply: "", question: digest), for: key)
        check(VegapunkDraftStore(directory: folder).draft(for: key, question: digest) == nil,
              "clearing the words drops the draft on disk", &ok)
        store.save(VegapunkDraft(picks: ["0": 0], question: digest), for: key)
        store.remove(key)
        check(VegapunkDraftStore(directory: folder).file.drafts.isEmpty, "a sent call's draft is removed", &ok)
    }

    // MARK: 3 - GL-01

    private static func checkAnOlderFileStillReads(_ ok: inout Bool) {
        print("\n-- GL-01: a file from another build still reads --")
        let folder = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(VegapunkDraftStore.fileName)
        // No version, no dates, one draft with no picks and one with an
        // unknown key: everything a newer or older build may leave behind.
        let json = """
            {"drafts": {"\(key)": {"reply": "keep the blue hour", "question": "\(digest)"},
                        "call:other": {"picks": {"0": 1}, "colour": "a key this build does not know"}}}
            """
        try? Data(json.utf8).write(to: url)
        let store = VegapunkDraftStore(directory: folder)
        check(store.loadStatus == .clean && store.file.version == 1,
              "it loads clean, at version 1: \(store.loadStatus)", &ok)
        check(store.draft(for: key, question: digest)?.reply == "keep the blue hour"
                && store.draft(for: key, question: digest)?.picks == [:],
              "a draft with no picks reads with none", &ok)
        check(store.file.drafts["call:other"]?.picks == ["0": 1] && store.file.drafts["call:other"]?.question == "",
              "a draft with no question is kept", &ok)
        check(store.draft(for: "call:other", question: digest) == nil,
              "but is never laid over a card, since nothing says which question it answered", &ok)
        check(store.file.drafts.count == 2, "a draft with no date is not pruned as ancient: \(store.file.drafts.count)", &ok)
    }

    private static func checkAnUndecodableFileIsCopiedAside(_ ok: inout Bool) {
        print("\n-- GL-01: an undecodable file is copied aside before anything writes over it --")
        let folder = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(VegapunkDraftStore.fileName)
        let garbage = Data("{\"drafts\": [not json".utf8)
        try? garbage.write(to: url)
        let store = VegapunkDraftStore(directory: folder)
        guard let backup = store.loadStatus.backupPath else {
            fail("the undecodable file was not copied aside: \(store.loadStatus)", &ok)
            return
        }
        check(FileManager.default.contents(atPath: backup) == garbage && store.file.drafts.isEmpty,
              "the copy holds the original bytes, and the store starts empty", &ok)
        check(!store.loadStatus.refusesWrites, "a copied file does not block the next write", &ok)
        store.save(VegapunkDraft(reply: "ship it", question: digest), for: key)
        check(VegapunkDraftStore(directory: folder).draft(for: key, question: digest)?.reply == "ship it"
                && FileManager.default.contents(atPath: backup) == garbage,
              "the next write lands, and the copy is untouched", &ok)
    }

    private static func checkAnUnreadableFileIsNeverWrittenOver(_ ok: inout Bool) {
        print("\n-- GL-01: a file that cannot be decoded or copied is never written over --")
        let folder = scratch()
        let url = folder.appendingPathComponent(VegapunkDraftStore.fileName)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let garbage = Data("{\"drafts\": [not json, and no copy of it can be made".utf8)
        try? garbage.write(to: url)
        // A read-only folder: the file reads, but no copy can be made beside
        // it. (A 000 file is no fixture here: a sensitive store's read sets
        // its own file back to 0600.)
        try? FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        let probe = folder.appendingPathComponent("probe")
        // Discriminating: the folder really refuses a new file (a root run
        // would not, and would prove nothing).
        guard !FileManager.default.createFile(atPath: probe.path, contents: Data()) else {
            fail("fixture: the 0500 folder still takes a new file, so the refusal was not checked", &ok)
            return
        }
        let store = VegapunkDraftStore(directory: folder)
        check(store.loadStatus.unpreserved && store.loadStatus.backupPath == nil && store.loadStatus.refusesWrites,
              "the store knows its bytes exist nowhere else: \(store.loadStatus)", &ok)
        store.save(VegapunkDraft(reply: "ship it", question: digest), for: key)
        check(FileManager.default.contents(atPath: url.path) == garbage,
              "the undecoded file's bytes are untouched", &ok)
        // The reporter records on a main-queue hop.
        VegapunkSnapshotSelfTest.spin(timeout: 2) { PersistenceFailureReporter.recent.first?.path == url.path }
        let report = PersistenceFailureReporter.recent.first
        check(report?.path == url.path && report?.what == VegapunkDraftStore.what
                && report?.reason.contains("left untouched") == true,
              "and the refusal is reported, not silent (GL-10): \(String(describing: report?.reason))", &ok)
    }

    // MARK: 4 - GL-35

    private static func checkPruning(_ ok: inout Bool) {
        print("\n-- GL-35: old drafts go, and at most 200 stay --")
        let folder = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        var clock = Date(timeIntervalSince1970: 1_797_502_000)
        let store = VegapunkDraftStore(directory: folder, now: { clock })
        store.save(VegapunkDraft(reply: "an old draft", question: digest), for: "call:old")
        clock = clock.addingTimeInterval(VegapunkDraftStore.keptFor - 60)
        store.save(VegapunkDraft(reply: "a new draft", question: digest), for: "call:new")
        clock = clock.addingTimeInterval(120)
        let later = VegapunkDraftStore(directory: folder, now: { clock })
        check(later.file.drafts.keys.sorted() == ["call:new"],
              "a draft untouched for 30 days goes at the next load: \(later.file.drafts.keys.sorted())", &ok)
        check(VegapunkDraftStore(directory: folder, now: { clock }).file.drafts.keys.sorted() == ["call:new"],
              "and the file says so too", &ok)

        for index in 0..<(VegapunkDraftStore.keptDrafts + 5) {
            clock = clock.addingTimeInterval(1)
            later.save(VegapunkDraft(reply: "draft \(index)", question: digest), for: "call:many-\(index)")
        }
        let kept = VegapunkDraftStore(directory: folder, now: { clock }).file.drafts
        check(kept.count == VegapunkDraftStore.keptDrafts && kept["call:new"] == nil && kept["call:many-0"] == nil
                && kept["call:many-\(VegapunkDraftStore.keptDrafts + 4)"] != nil,
              "at most \(VegapunkDraftStore.keptDrafts) stay, the newest: \(kept.count)", &ok)
    }

    // MARK: 5 - the redirect

    private static func checkTheRedirect(_ ok: inout Bool) {
        print("\n-- a store built with no folder lands in the scratch root --")
        guard let redirected = ProcessInfo.processInfo.environment[VegapunkDraftStore.directoryVariable],
              !redirected.isEmpty else {
            fail("\(VegapunkDraftStore.directoryVariable) is not set in a self-test process: the redirect is missing", &ok)
            return
        }
        let store = VegapunkDraftStore()
        let real = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(AppPaths.applicationSupportFolderName, isDirectory: true)
        check(store.url.path == URL(fileURLWithPath: redirected).appendingPathComponent("drafts.json").path
                && !store.url.path.hasPrefix(real.path),
              "the bare store's file: \(store.url.path)", &ok)
    }

    // MARK: 6 - picks read back

    private static func checkThePicksACardReadsBack(_ ok: inout Bool) {
        print("\n-- the picks a card reads back drop any that no longer fit --")
        let questions = [VegapunkCardSelfTest.required, VegapunkCardSelfTest.skippable]
        let draft = VegapunkDraft(picks: ["0": 1, "1": -1, "2": 0, "x": 0, "-1": 0], question: digest)
        check(draft.picks(for: questions) == [0: .option(1), 1: .instead],
              "a pick past the questions, a bad key and a bad index go: \(draft.picks(for: questions))", &ok)
        let stale = VegapunkDraft(picks: ["0": 5], question: digest)
        check(stale.picks(for: questions).isEmpty, "an option the question no longer has goes", &ok)
        let picks: [Int: VegapunkPick] = [0: .option(1), 1: .instead]
        check(VegapunkDraft(picks: VegapunkDraft.stored(picks)).picks(for: questions) == picks,
              "stored and read back, the picks are the same", &ok)
    }
}

#endif
