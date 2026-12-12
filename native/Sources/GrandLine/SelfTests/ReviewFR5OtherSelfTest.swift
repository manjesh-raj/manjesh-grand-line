// Grand Line - native macOS app.
//
// The "other issues" of full review 5 that a pure function or a source guard
// can pin: FR5-O-01's backup coverage and FR5-O-02's storage clean-up. The
// sections' round trips are in `BackupStoreSectionsSelfTest`, the page in
// `IntentsBackupSettingsViewSelfTest`, FR5-O-03's guards in
// `ReviewFR5UISelfTest` and FR5-O-05's timeline in `DayPlanSelfTest`.
// Run with `FM_RUN_REVIEW_FR5_OTHER_TESTS=1 .build/debug/GrandLine`.
//
// Headless: no window, no view hierarchy.

// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import Foundation

enum ReviewFR5OtherSelfTest {

    static func run() -> Bool {
        var ok = true
        let cases: [(String, () -> String?)] = [
            ("FR5-O-01: the scan finds the stores the review named", test_scanFindsTheNamedStores),
            ("FR5-O-01: the scan catches a store with no backup decision", test_scanCatchesAnUndecidedStore),
            ("FR5-O-01: every store under the data root has a backup decision", test_everyStoreHasADecision),
            ("FR5-O-01: every decision names a store the code still has", test_noStaleDecision),
            ("FR5-O-01: every section is one module, and the page does not say everything", test_sectionsAndWording),
            ("FR5-O-02: clearing article text keeps the highlights", test_clearKeepsHighlights),
            ("FR5-O-02: the Storage row measures the whole folder", test_storageUsage),
        ]
        for (name, body) in cases {
            if let failure = body() {
                fail("\(name): \(failure)", &ok)
            } else {
                print("  ok  \(name)")
            }
        }
        print(ok ? "ReviewFR5OtherSelfTest: all checks passed" : "ReviewFR5OtherSelfTest: FAILED")
        return ok
    }

    // MARK: FR5-O-01 - the scan

    /// A store's place, as its source names it.
    struct Found: Hashable {
        let name: String
        /// Named under another store's synced root (`sync.dataRoot`), so it
        /// is decided by a storage path that ends with it.
        let nested: Bool
    }

    /// Every name a store resolves directly under `AppPaths.dataRoot()`,
    /// every synced `...Subpath`, and every folder nested under a synced
    /// store's `dataRoot`, in one file's text (comments stripped).
    static func storeNames(in text: String) -> Set<Found> {
        var out = Set<Found>()
        let patterns: [(String, Bool)] = [
            (#"AppPaths\.dataRoot\(\)\s*\.appendingPathComponent\("([^"]+)""#, false),
            (#"static let \w*[sS]ubpath = "([^"]+)""#, false),
            (#"\bsync\.dataRoot\.appendingPathComponent\("([^"]+)""#, true),
        ]
        for (pattern, nested) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                out.insert(Found(name: String(text[range]), nested: nested))
            }
        }
        return out
    }

    /// The scan over the app's own sources: name to the files that use it.
    static func scannedStores() -> [Found: [String]]? {
        guard let files = SelfTestSources.appSourceFiles(), files.count > 300 else { return nil }
        var out: [Found: [String]] = [:]
        for url in files {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for found in storeNames(in: FeatureInventorySelfTest.stripComments(text)) {
                out[found, default: []].append(url.lastPathComponent)
            }
        }
        return out
    }

    static func isDecided(_ found: Found) -> Bool {
        let storage = BackupCoverage.modules.flatMap(\.storage)
        return found.nested ? storage.contains { $0.hasSuffix("/" + found.name) } : storage.contains(found.name)
    }

    private static func test_scanFindsTheNamedStores() -> String? {
        guard let scanned = scannedStores() else { return "SKIPPED LOUDLY: the app's sources are not readable from here" }
        let names = Set(scanned.keys.map(\.name))
        let expected: Set = ["voice-memos", "reading-list-articles", "day-plan", "expiry-reminders", "local-projects.json",
                             "schedules.json", "scratchpad.json", "GrandLineDocs/reading-list", "GrandLineDocs/runbooks",
                             "GrandLineDocs/personal-tasks", "commands"]
        let missing = expected.subtracting(names)
        return missing.isEmpty ? nil : "the scan no longer finds \(missing.sorted()) - the guard below would check nothing"
    }

    /// The guard's own discriminating power, on a store that does not exist.
    private static func test_scanCatchesAnUndecidedStore() -> String? {
        let source = """
        static func storeURL() -> URL {
            return AppPaths.dataRoot()
                .appendingPathComponent("brand-new-store.json")
        }
        static let notesSubpath = "GrandLineDocs/brand-new-notes"
        """
        let found = storeNames(in: source)
        guard found == [Found(name: "brand-new-store.json", nested: false),
                        Found(name: "GrandLineDocs/brand-new-notes", nested: false)] else {
            return "the scan read \(found) from a two-store fixture"
        }
        guard found.allSatisfy({ !isDecided($0) }) else { return "an invented store reads as decided" }
        guard isDecided(Found(name: "voice-memos", nested: false)),
              isDecided(Found(name: "commands", nested: true)) else { return "a decided store reads as undecided" }
        return nil
    }

    /// The guard itself: a store registered under the data root with no
    /// backup decision fails here, by name and file.
    private static func test_everyStoreHasADecision() -> String? {
        guard let scanned = scannedStores() else { return "SKIPPED LOUDLY: the app's sources are not readable from here" }
        let undecided = scanned.filter { !isDecided($0.key) }
            .map { "\"\($0.key.name)\" (\($0.value.sorted().joined(separator: ", ")))" }.sorted()
        guard undecided.isEmpty else {
            return "these stores have no backup decision: \(undecided.joined(separator: "; ")). "
                + "Add each to a module in BackupCoverage.swift: Included (with a section), Optional, Sealed, "
                + "Kept by git sync, or Not included with the reason"
        }
        return nil
    }

    private static func test_noStaleDecision() -> String? {
        guard let scanned = scannedStores() else { return "SKIPPED LOUDLY: the app's sources are not readable from here" }
        let direct = Set(scanned.keys.filter { !$0.nested }.map(\.name))
        let nested = Set(scanned.keys.filter(\.nested).map(\.name))
        var stale: [String] = []
        var seen: [String: String] = [:]
        for module in BackupCoverage.modules {
            for name in module.storage {
                if let other = seen[name] { stale.append("\"\(name)\" is in both \(other) and \(module.title)") }
                seen[name] = module.title
                let known = direct.contains(name)
                    || nested.contains { name.hasSuffix("/" + $0) } && direct.contains { name.hasPrefix($0 + "/") }
                if !known { stale.append("\(module.title) names \"\(name)\", which no store uses") }
            }
        }
        return stale.isEmpty ? nil : stale.joined(separator: "; ")
    }

    private static func test_sectionsAndWording() -> String? {
        for section in BackupStoreSection.allCases {
            let carrying = BackupCoverage.modules.filter { $0.section == section }
            guard carrying.count == 1 else { return "\(section.rawValue) is carried by \(carrying.count) modules" }
            guard carrying[0].status == (section.isOptional ? .optional : .included) else {
                return "\(section.rawValue) is listed as \(carrying[0].status.rawValue)"
            }
        }
        for status in [BackupCoverage.Status.included, .optional, .sealed, .gitSync, .notIncluded]
        where !BackupCoverage.modules.contains(where: { $0.status == status }) {
            return "no module is \(status.rawValue) - the list no longer shows every kind of answer"
        }
        let hero = SettingsController.Category.backup.heroDescription
        guard !hero.localizedCaseInsensitiveContains("everything") else { return "the Backup page still says \"\(hero)\"" }
        let words = SettingsHeroWords.backup(lastExport: nil, hosts: 1, snippets: 1).body ?? ""
        guard !words.localizedCaseInsensitiveContains("everything") else { return "the split card says \"\(words)\"" }
        return nil
    }

    // MARK: FR5-O-02

    private static func article(_ id: String, blocks: Int, highlights: Int) -> ReaderArticle {
        ReaderArticle(linkID: id, url: "https://example.com/\(id)", title: id, site: "example.com", byline: nil,
                      savedAt: Date(timeIntervalSince1970: 1_800_000_000), state: .saved,
                      blocks: (0..<blocks).map { .init(kind: .paragraph, text: "Paragraph \($0) of \(id).") },
                      highlights: (0..<highlights).map {
                          .init(id: "h\($0)", block: 0, start: 0, length: 4, text: "Para",
                                createdAt: Date(timeIntervalSince1970: 1_800_000_000), sentToPageID: nil)
                      })
    }

    private static func test_clearKeepsHighlights() -> String? {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("gl-fr5-other-articles-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ReaderArticleStore(directory: dir)
        store.save(article("kept", blocks: 3, highlights: 2))
        store.save(article("plain", blocks: 3, highlights: 0))
        let broken = dir.appendingPathComponent("broken.json")
        try? Data("not json".utf8).write(to: broken)
        // Discriminating power: the fixture really holds text to clear.
        guard store.article(id: "kept")?.blocks.count == 3, store.article(id: "plain") != nil else {
            return "the fixture did not save its articles"
        }
        let cleared = store.clearSavedText()
        guard cleared == 2 else { return "cleared \(cleared) articles, expected 2" }
        guard let kept = store.article(id: "kept") else { return "an article with highlights was deleted" }
        guard kept.blocks.isEmpty else { return "its text is still there (\(kept.blocks.count) blocks)" }
        guard kept.highlights.count == 2 else { return "its highlights went (\(kept.highlights.count) left)" }
        guard kept.state == .saved else { return "it reads as a page with no text (\(kept.state))" }
        guard store.article(id: "plain") == nil else { return "an article with no highlights was kept" }
        guard (try? String(contentsOf: broken, encoding: .utf8)) == "not json" else {
            return "a file that does not decode was changed (GL-01)"
        }
        guard store.clearSavedText() == 0 else { return "a second clear found text to clear" }
        return nil
    }

    private static func test_storageUsage() -> String? {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("gl-fr5-other-usage-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        guard LocalStorageUsage.measure(directory: dir) == .none else { return "a missing folder is not empty" }
        try? FileManager.default.createDirectory(at: dir.appendingPathComponent("a"), withIntermediateDirectories: true)
        try? Data(count: 1500).write(to: dir.appendingPathComponent("a/one.m4a"))
        try? Data(count: 500).write(to: dir.appendingPathComponent("two.json"))
        let usage = LocalStorageUsage.measure(directory: dir)
        guard usage.files == 2, usage.bytes == 2000, !usage.unreadable else { return "measured \(usage)" }
        guard usage.phrase.hasPrefix("2 files, ") else { return "reads \(usage.phrase)" }
        // A file where the folder should be is "could not be read", never
        // "none" (GL-21).
        let file = dir.appendingPathComponent("two.json")
        guard LocalStorageUsage.measure(directory: file).unreadable else { return "a file read as an empty folder" }
        return nil
    }
}

#endif
