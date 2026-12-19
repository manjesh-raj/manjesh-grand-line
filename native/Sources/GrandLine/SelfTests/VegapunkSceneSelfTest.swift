// Grand Line - native macOS app.
//
// Vegapunk, Phase 2: the sea, headless (`FM_RUN_VEGAPUNK_SCENE_TESTS`). The
// window-backed half - real pointer and key events, frames at the runner's
// scale, the toolbar button and the motion gate - is
// `VegapunkSceneWindowChecks`, which `FM_RUN_VEGAPUNK_VIEW_TESTS` runs.
//
// What it pins:
//
//  1. **The fixture's sea**: one ship for each In flight row, in its order
//     and with its row's id, each look from the crew state, the lanes and
//     starting angles, three lights for three calls, the words under each
//     hull, the card's rows, and what VoiceOver reads for the sea, the
//     island and each ship.
//  2. **Effort and model**: firstmate's effort words to sails, a word the
//     sails cannot show written out, nothing read as not known, and both
//     keys decoded when the snapshot carries them.
//  3. **Every look**, a remote task and a row with no task record. A
//     question or a live hold outranks the crew state, and nothing that is
//     not known is ever drawn working (GL-14).
//  4. **The lights**: none, some, six, past six with the total written, and
//     a failed read dashed with "? not known" rather than six dark lights.
//  5. **A failed read** keeps the ships as outlines under the note, and a
//     reading with no snapshot draws no sea rather than an empty one.
//  6. **Bounded (GL-35)**: past 24 ships the rest are counted and left to
//     the list, and a ship picture no ship uses is dropped.
//  7. **The route** and its words, which never overlap, and the tag's
//     middle cut.
//  8. **The layer tree, built with no window**: the island in the middle,
//     the far half of the orbit behind it and the near half in front, the
//     tags a roomy, a crowded and a small sea keep, the card clear of the
//     ship it shows, and the elements VoiceOver reads and presses.
//  9. **Motion**: loops run on screen with `HelmMotion.Loop` periods at no
//     more than 30 frames a second, and Pause motion, Reduce Motion and off
//     screen each hold every loop still. A pinned ship stops the ships alone.
//     A ship stopped mid-turn holds where it is drawn. The first mate's three
//     states each run their own loop.
// 10. **Theme (GL-24)**: a theme change repaints the sea and runs nothing.
// 11. **The SVG path's smooth curves** (`S`, `s`), which the sea's art is the
//     first to use, against their explicit equivalents.
// 12. **Source guard**: every loop in the sea's files takes its period from
//     `HelmMotion.Loop`, never a number.
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

@MainActor
enum VegapunkSceneSelfTest {

    static func run() -> Bool {
        let savedReduced = HelmMotion.reducedOverrideForTests
        let savedTheme = ThemeManager.shared.theme
        let savedPaused = AppSettings.shared.vegapunkMotionPaused
        defer {
            HelmMotion.reducedOverrideForTests = savedReduced
            ThemeManager.shared.setTheme(savedTheme)
            AppSettings.shared.vegapunkMotionPaused = savedPaused
        }
        var ok = true
        let cases: [(inout Bool) -> Void] = [
            checkTheFixturesSea, checkEffortAndModel, checkEveryLook, checkTheLights, checkAFailedRead,
            checkTheBounds, checkTheRouteAndTheTags, checkTheLayerTree, checkTheCardsPlace, checkMotion,
            checkTheFirstMatesLoops, checkTheThemeRepaintsAndRunsNothing, checkTheSmoothCurves,
            checkTheLoopsTakeTokens,
        ]
        for each in cases {
            HelmMotion.reducedOverrideForTests = false
            var caseOK = true
            autoreleasepool { each(&caseOK) }
            ok = ok && caseOK
        }
        print(ok ? "VegapunkSceneSelfTest: all checks passed" : "VegapunkSceneSelfTest: FAILED")
        return ok
    }

    // MARK: Fixtures

    static let readAt = Date(timeIntervalSince1970: 1_797_502_000)
    static let failedAt = readAt.addingTimeInterval(600)
    /// A fixed clock, so no case depends on the Mac's locale.
    static func clock(_ date: Date) -> String {
        date == readAt ? "10:06" : date == failedAt ? "10:16" : "?"
    }

    static let phase0 = "flight:grandline-vegapunk-phase0"
    static let scout = "flight:grandline-energy-scout"
    static let lockFix = "flight:grandline-lock-fix"
    static let unknownLane = "flight:grandline-unknown-lane"

    static func fullSea(_ ok: inout Bool) -> VegapunkSea? {
        guard let snapshot = VegapunkSnapshotSelfTest.fullSnapshot(),
              let sea = VegapunkSceneModel.sea(from: .read(snapshot, at: readAt), clock: clock) else {
            fail("the real-shaped fixture gave no sea", &ok)
            return nil
        }
        return sea
    }

    /// A snapshot of in-flight `records` and their `tasks`.
    static func snapshot(_ records: [String], _ tasks: [String]) -> VegapunkFleetSnapshot? {
        VegapunkSnapshotSelfTest.decode("""
            {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z",
             "backlog": {"records": [\(records.joined(separator: ", "))]},
             "tasks": [\(tasks.joined(separator: ", "))]}
            """)
    }

    static func record(_ id: String, _ extra: String = "") -> String {
        #"{"id": "\#(id)", "state": "in_flight", "structured": true, "title": "Task \#(id)", "repo": "grand-line"\#(extra)}"#
    }

    static func task(_ id: String, _ state: String?, _ extra: String = "") -> String {
        let current = state.map { #", "current_state": {"state": "\#($0)", "detail": "detail of \#(id)"}"# } ?? ""
        return #"{"id": "\#(id)", "project": "grand-line"\#(current)\#(extra)}"#
    }

    /// A sea of `count` working ships.
    static func workingSea(_ count: Int) -> VegapunkSea? {
        let ids = (0..<count).map { "t\($0)" }
        guard let snapshot = snapshot(ids.map { record($0) }, ids.map { task($0, "working") }) else { return nil }
        return VegapunkSceneModel.sea(from: .read(snapshot, at: readAt), clock: clock)
    }

    /// The sea, laid out at `size` with no window.
    static func scene(_ sea: VegapunkSea, size: NSSize = NSSize(width: 760, height: 440),
                      theme: HelmTheme = .dusk) -> VegapunkSceneView {
        let view = VegapunkSceneView(frame: NSRect(origin: .zero, size: size))
        view.render(sea, theme: theme)
        settle(view)
        return view
    }

    static func settle(_ view: NSView) {
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
    }

    static func node(_ view: VegapunkSceneView, _ id: String) -> VegapunkShipNode? {
        view.nodes.first { $0.id == id }
    }

    /// Every animation under `layer`.
    static func animations(under layer: CALayer?) -> Int {
        guard let layer else { return 0 }
        return (layer.animationKeys()?.count ?? 0) + (layer.sublayers ?? []).reduce(0) { $0 + animations(under: $1) }
    }

    /// Every animation on the sea's own layers. They hang off the canvas
    /// subview's layer, which is not a sublayer of the scene's own layer
    /// while the scene has no window, so a count from `view.layer` read 0
    /// there whatever ran.
    static func animations(in view: VegapunkSceneView) -> Int {
        animations(under: view.stage.superlayer)
    }

    static func same(_ a: CGColor?, _ b: NSColor) -> Bool {
        guard let a, let ns = NSColor(cgColor: a) else { return false }
        let x = HelmContrast.components(ns), y = HelmContrast.components(b)
        return abs(x.0 - y.0) < 0.004 && abs(x.1 - y.1) < 0.004 && abs(x.2 - y.2) < 0.004
    }

    // MARK: 1 - the fixture's sea

    private static func checkTheFixturesSea(_ ok: inout Bool) {
        print("\n-- the fixture's sea: ships, looks, lanes, lights and words --")
        guard let sea = fullSea(&ok) else { return }
        check(sea.ships.map(\.id) == [phase0, scout, lockFix, unknownLane],
              "one ship for each In flight row, in its order: \(sea.ships.map(\.id))", &ok)
        check(sea.ships.map(\.look) == [.working, .done, .needsYou, .unknown],
              "working, done, a question, and a state that cannot be read: \(sea.ships.map(\.look))", &ok)
        check(sea.ships.map(\.isSailing) == [true, false, true, false],
              "only the working ship and the one that needs you sail", &ok)
        check(sea.ships.map(\.lane) == [0, 1, 0, 1] && sea.ships.map(\.startAngle) == [28, 62, 208, 242],
              "the lanes alternate and each lane's ships are spaced evenly: "
                + "\(sea.ships.map(\.lane)) \(sea.ships.map(\.startAngle))", &ok)
        check(sea.lights == .count(3) && sea.lights.lit == 3 && sea.lights.plaque == nil,
              "three lights for the badge's three calls: \(sea.lights)", &ok)
        check(sea.ships.map(\.label) == ["grandline-vegapunk-phase0", "grandline-energy-scout", "grandline-lock-fix",
                                         "grandline-unknown-lane ?"],
              "with no model the hull carries the task id, and an unknown one a question mark: "
                + "\(sea.ships.map(\.label))", &ok)
        check(sea.ships.allSatisfy { $0.effort == .notKnown(word: nil) && $0.card.effort.words == "Not known" },
              "the snapshot carries no effort, so every card says Not known", &ok)
        check(!sea.readFailed && sea.failedNote == nil && sea.hiddenShips == 0 && sea.notes.isEmpty,
              "a good read writes nothing in the sea's corner", &ok)

        let cards = Dictionary(uniqueKeysWithValues: sea.ships.map { ($0.id, $0.card) })
        check(cards[phase0]?.state == "Working" && cards[phase0]?.stateTone == .good
                && cards[phase0]?.task == "Vegapunk phase 0, the desk" && cards[phase0]?.project == "grand-line"
                && cards[phase0]?.progress?.words == "3 of 4 \u{00B7} Review" && cards[phase0]?.model == "Not known",
              "the working ship's card: \(String(describing: cards[phase0]))", &ok)
        check(cards[scout]?.state == "Done" && cards[scout]?.progress?.words == "4 of 4 \u{00B7} Landing",
              "a crewmate that is done is landing", &ok)
        check(cards[lockFix]?.state == "Needs you" && cards[lockFix]?.stateTone == .attention
                && cards[lockFix]?.now.hasPrefix("Asked: ") == true
                && cards[lockFix]?.progress?.words == "2 of 4 \u{00B7} Build",
              "the question outranks parked, and the card says what was asked: "
                + "\(String(describing: cards[lockFix]?.now))", &ok)
        check(cards[unknownLane]?.state == "Unknown" && cards[unknownLane]?.progress == nil
                && cards[unknownLane]?.now.hasSuffix("The state is not known, so no lamp is drawn.") == true,
              "a state that cannot be read has no route and says why it draws no lamp: "
                + "\(String(describing: cards[unknownLane]?.now))", &ok)

        check(sea.summary == "4 ships at sea: 1 needs you, 1 working, 1 done, 1 not known.",
              "the sea's VoiceOver summary: \(sea.summary)", &ok)
        check(sea.islandLabel == "Egghead dome island. The first mate is idle. "
                + "3 of 6 lights are lit, one for each call waiting on you.",
              "the island's VoiceOver label: \(sea.islandLabel)", &ok)
        let spoken = sea.ships.first { $0.id == lockFix }?.accessibilityLabel ?? ""
        check(spoken.hasPrefix("grandline-lock-fix: Needs you. Asked: ")
                && spoken.hasSuffix("Effort not known. Project grand-line."),
              "a ship's VoiceOver label says its task, state, last words, effort and project: \(spoken)", &ok)
    }

    // MARK: 2 - effort and model

    private static func checkEffortAndModel(_ ok: inout Bool) {
        print("\n-- effort and model: sails, words, and the two keys --")
        let cases: [(String?, Int?, String)] = [
            ("low", 1, "Low, a sloop"), ("medium", 2, "Medium, a brig"), ("high", 3, "High, a frigate"),
            ("xhigh", 4, "Extra high, a galleon"), ("max", 4, "Max, a galleon"), ("ultra", 4, "Ultra, a galleon"),
            ("HIGH", 3, "High, a frigate"), (" high ", 3, "High, a frigate"), ("turbo", nil, "Not known (turbo)"),
            (nil, nil, "Not known"), ("", nil, "Not known"), ("  ", nil, "Not known"),
        ]
        for (raw, sails, words) in cases {
            let effort = VegapunkEffort(raw: raw)
            check(effort.sailCount == sails && effort.words == words,
                  "effort \(String(describing: raw)) is \(String(describing: effort.sailCount)) sails, "
                    + "\"\(effort.words)\"", &ok)
        }
        guard let snapshot = snapshot(
            [record("a"), record("b"), record("c")],
            [task("a", "working", #", "model": "opus-5.5", "effort": "high""#),
             task("b", "working", #", "model": 5, "effort": ["high"]"#),
             task("c", "working")]),
              let sea = VegapunkSceneModel.sea(from: .read(snapshot, at: readAt), clock: clock) else {
            fail("the model and effort fixture gave no sea", &ok)
            return
        }
        let a = sea.ships[0], b = sea.ships[1], c = sea.ships[2]
        check(a.label == "opus-5.5" && a.card.model == "opus-5.5" && a.effort.sailCount == 3
                && a.accessibilityLabel.contains("Effort high, a frigate."),
              "a task with a model and an effort: the model under the hull, three sails: \(a.label)", &ok)
        check(b.label == "b" && b.card.model == "Not known" && b.effort == .notKnown(word: nil),
              "keys of the wrong type read as not given, never as a guess", &ok)
        check(c.label == "c" && c.effort == .notKnown(word: nil),
              "a task with neither key: the id under the hull, effort not known", &ok)
    }

    // MARK: 3 - every look

    private static func checkEveryLook(_ ok: inout Bool) {
        print("\n-- every look, a remote task, and a row with no task record (GL-14) --")
        let held = #", "hold_kind": "captain", "hold_bucket": "live", "captain_actionable": true, "hold_reason": "Pick one""#
        let asked = #", "hints": {"open_decisions": [{"key": "k", "summary": "Which one?"}]}"#
        let rows: [(String, String, String?, String, String)] = [
            // id, the record's extra keys, the crew state, the task's extra keys, the look expected
            ("w", "", "working", "", "working"),
            ("b", "", "blocked", "", "blocked"),
            ("p", "", "paused", "", "paused"),
            ("k", "", "parked", "", "paused"),
            ("f", "", "failed", "", "failed"),
            ("d", "", "done", "", "done"),
            ("u", "", "unknown", "", "unknown"),
            ("o", "", "mystery", "", "unknown"),
            ("q", "", "working", asked, "needsYou"),
            ("h", held, "working", "", "needsYou"),
            ("r", "", "unknown", #", "remote": {"host": "builder-1", "root": "/srv/fm"}"#, "unknown"),
        ]
        let free = #"{"state": "in_flight", "raw": "free-form handoff note", "id": null, "structured": false}"#
        guard let snapshot = snapshot(rows.map { record($0.0, $0.1) } + [record("n"), free],
                                      rows.map { task($0.0, $0.2, $0.3) }),
              let sea = VegapunkSceneModel.sea(from: .read(snapshot, at: readAt), clock: clock) else {
            fail("the looks fixture gave no sea", &ok)
            return
        }
        let ships = Dictionary(uniqueKeysWithValues: sea.ships.compactMap { ship in ship.taskID.map { ($0, ship) } })
        check(sea.ships.count == rows.count + 1, "every task row is a ship and the free-form line is not: "
                + "\(sea.ships.count)", &ok)
        for (id, _, _, _, expected) in rows {
            let look = ships[id].map { "\($0.look)" }
            check(look == expected, "\(id): \(look ?? "no ship"), expected \(expected)", &ok)
        }
        check(sea.ships.filter(\.isSailing).compactMap(\.taskID).sorted() == ["h", "q", "w"],
              "only working ships and calls sail", &ok)
        check(ships["b"]?.card.now == "detail of b" && ships["f"]?.card.stateTone == .alarm,
              "a stopped ship's card gives its reason first, and failed is the alarm tone", &ok)
        check(ships["q"]?.card.now == "Asked: Which one?" && ships["h"]?.card.now == "Waiting on you: Pick one",
              "a question and a live hold each say what is asked", &ok)
        check(ships["o"]?.card.state == "Mystery" && ships["o"]?.card.stateTone == .attention,
              "a state firstmate has no word for is written as given, and is not known", &ok)
        check(ships["r"]?.card.now.hasPrefix("Runs on builder-1.") == true && ships["r"]?.label == "r ?",
              "a remote task says where it runs: \(String(describing: ships["r"]?.card.now))", &ok)
        let none = ships["n"]
        check(none?.look == .unknown && none?.label == "n ?" && none?.card.state == "No task record"
                && none?.card.stateTone == .quiet && none?.card.progress == nil
                && none?.card.now.hasPrefix("firstmate has no task record") == true,
              "a row with no task record is the outline and says so", &ok)
        let notKnown = ["u", "o", "r", "n"].compactMap { ships[$0] }
        check(notKnown.count == 4 && notKnown.allSatisfy { $0.look == .unknown && !$0.isSailing },
              "nothing that is not known is drawn working or sails (GL-14)", &ok)
    }

    // MARK: 4 - the lights

    private static func checkTheLights(_ ok: inout Bool) {
        print("\n-- the lights: none, some, six, past six, and not known --")
        let counts: [(Int, Int, String?)] = [(0, 0, nil), (1, 1, nil), (6, 6, nil), (7, 6, "7 waiting"),
                                             (12, 6, "12 waiting"), (-1, 0, nil)]
        for (count, lit, plaque) in counts {
            let lights = VegapunkSea.Lights.count(count)
            check(lights.lit == lit && lights.plaque == plaque,
                  "\(count) waiting lights \(lights.lit) and writes \(String(describing: lights.plaque))", &ok)
        }
        check(VegapunkSea.Lights.notKnown.lit == 0 && VegapunkSea.Lights.notKnown.plaque == "? not known",
              "a count that is not known lights none and says so", &ok)
        let lead = "Egghead dome island. The first mate is idle. "
        let labels: [(VegapunkSea.Lights, String)] = [
            (.count(0), lead + "No lights are lit. Nothing waits on you."),
            (.count(1), lead + "1 of 6 lights is lit, one for each call waiting on you."),
            (.count(8), lead + "6 of 6 lights are lit, one for each call waiting on you, "
                + "and the number 8 is written beside them."),
            (.notKnown, lead + "The last fleet read failed, so the count of calls is not known."),
        ]
        for (lights, label) in labels {
            let words = VegapunkSceneModel.islandLabel(lights: lights, firstMate: .idle)
            check(words == label, "the island says: \(words)", &ok)
        }

        // As drawn.
        let island = VegapunkIslandNode()
        island.place(at: CGPoint(x: 200, y: 150), size: CGSize(width: 260, height: 222), scale: 2)
        let palette = VegapunkScenePalette.forTheme(.dusk)
        for (count, lit) in [(2, 2), (8, 6)] {
            island.render(firstMate: .idle, lights: .count(count), greyed: false, palette: palette, themeID: "dusk")
            let drawnLit = island.lights.filter { same($0.fillColor, VegapunkScenePalette.lampCall) }.count
            let hollow = island.lights.filter { $0.fillColor == nil && $0.lineDashPattern == nil }.count
            check(drawnLit == lit && hollow == 6 - lit, "\(count) waiting draws \(drawnLit) lit and \(hollow) hollow", &ok)
            let plaqueWords = (island.plaqueText.string as? NSAttributedString)?.string ?? island.plaqueText.string as? String
            check(island.plaque.isHidden == (count <= 6) && (count <= 6 || plaqueWords == "\(count) waiting"),
                  "\(count) waiting: the plaque is \(island.plaque.isHidden ? "hidden" : "shown") "
                    + "with \(String(describing: plaqueWords))", &ok)
        }
        island.render(firstMate: .idle, lights: .notKnown, greyed: true, palette: palette, themeID: "dusk")
        let plaqueWords = (island.plaqueText.string as? NSAttributedString)?.string ?? island.plaqueText.string as? String
        check(island.lights.allSatisfy { $0.fillColor == nil && $0.lineDashPattern != nil }
                && !island.plaque.isHidden && plaqueWords == "? not known",
              "a failed read dashes all six lights and writes ? not known, never six dark lights", &ok)
    }

    // MARK: 5 - a failed read

    private static func checkAFailedRead(_ ok: inout Bool) {
        print("\n-- a failed read: outlines and the note; no snapshot, no sea --")
        guard let snapshot = VegapunkSnapshotSelfTest.fullSnapshot(),
              let sea = VegapunkSceneModel.sea(from: .failed(.notJSON, at: failedAt, last: snapshot, lastReadAt: readAt),
                                               clock: clock) else {
            fail("a failed read over a kept snapshot gave no sea", &ok)
            return
        }
        check(sea.readFailed && sea.ships.count == 4 && sea.ships.allSatisfy { $0.look == .unknown && !$0.isSailing },
              "every ship is the outline, and none sails", &ok)
        check(sea.lights == .notKnown && sea.failedNote == "Read failed at 10:16 \u{00B7} states not known"
                && sea.notes == [sea.failedNote].compactMap { $0 },
              "the lights are not known and the corner says when the read failed: "
                + "\(String(describing: sea.failedNote))", &ok)
        check(sea.ships.allSatisfy { $0.card.state == "Not known" && $0.card.progress == nil
                && $0.card.now == "The last fleet read failed at 10:16, so this ship\u{2019}s state is not known."
                && $0.label.hasSuffix(" ?") },
              "every card says the read failed and claims no route", &ok)
        check(sea.summary == "4 ships at sea. The last fleet read failed, so their states are not known.",
              "the summary: \(sea.summary)", &ok)
        let view = scene(sea)
        check(view.island.greyed && view.island.shownState == .notKnown
                && view.debugNoteText == "Read failed at 10:16 \u{00B7} states not known",
              "drawn: the island greys and the note is written: \(String(describing: view.debugNoteText))", &ok)

        let none: [(String, VegapunkReading)] = [
            ("not read", .notRead), ("reading", .reading), ("no home", .noHome(path: "/tmp/nowhere")),
            ("failed first read", .failed(.notJSON, at: failedAt, last: nil, lastReadAt: nil)),
        ]
        for (name, reading) in none {
            check(VegapunkSceneModel.sea(from: reading, clock: clock) == nil,
                  "\(name): no sea, rather than an empty one", &ok)
        }
        guard let empty = VegapunkSnapshotSelfTest.decode(VegapunkSnapshotSelfTest.emptyJSON),
              let calm = VegapunkSceneModel.sea(from: .read(empty, at: readAt), clock: clock) else {
            fail("the empty fleet gave no sea", &ok)
            return
        }
        check(calm.ships.isEmpty && calm.lights == .count(0) && calm.summary == "No ship is at sea. No task is in flight.",
              "a read, empty fleet is a calm sea with its lights out, and says so", &ok)
    }

    // MARK: 6 - bounds

    private static func checkTheBounds(_ ok: inout Bool) {
        print("\n-- bounded: 24 ships at most, and the picture cache (GL-35) --")
        let ids = (0..<30).map { "t\($0)" }
        guard let snapshot = snapshot(ids.map { record($0) }, []),
              let sea = VegapunkSceneModel.sea(from: .read(snapshot, at: readAt), clock: clock) else {
            fail("the thirty-row fixture gave no sea", &ok)
            return
        }
        check(sea.ships.count == VegapunkSceneModel.maximumShips && sea.hiddenShips == 6
                && sea.hiddenWords == "+6 more in the list" && sea.notes == ["+6 more in the list"],
              "thirty rows draw \(sea.ships.count) ships and leave \(sea.hiddenShips) to the list", &ok)
        check(sea.summary == "30 ships at sea: 24 not known, 6 left to the list.", "the summary: \(sea.summary)", &ok)
        let view = scene(sea)
        check(view.nodes.count == 24 && view.debugNoteText == "+6 more in the list",
              "drawn: 24 ships and the note", &ok)

        guard let full = fullSea(&ok), let one = workingSea(1) else { return }
        view.render(full, theme: .dusk)
        settle(view)
        check(view.debugPictureCount == 4, "four looks, four pictures: \(view.debugPictureCount)", &ok)
        view.render(one, theme: .dusk)
        settle(view)
        check(view.nodes.count == 1 && view.debugPictureCount == 1,
              "a sea of one keeps one picture: \(view.debugPictureCount)", &ok)

        // A backlog that names one task twice would give two ships one id,
        // and a ship is found by its id. The sea keeps the first.
        guard let twins = Self.snapshot([record("twin"), record("solo"), record("twin")],
                                   [task("twin", "working"), task("solo", "working")]),
              let twinSea = VegapunkSceneModel.sea(from: .read(twins, at: readAt), clock: clock) else {
            fail("the repeated-id fixture gave no sea", &ok)
            return
        }
        check(twins.backlog.records.filter { $0.id == "twin" }.count == 2, "fixture: the backlog names twin twice", &ok)
        check(twinSea.ships.map(\.id) == ["flight:twin", "flight:solo"] && twinSea.hiddenShips == 0,
              "a repeated id draws one ship, the first: \(twinSea.ships.map(\.id))", &ok)
        // The view keys the ships it keeps by id. Even handed a sea that
        // repeats one, it drops what it does not reuse by identity, so no
        // ship is left behind on the stage.
        let doubled = VegapunkSea(ships: twinSea.ships + [twinSea.ships[0]], hiddenShips: 0, lights: twinSea.lights,
                                  firstMate: twinSea.firstMate, readFailed: false, islandLabel: twinSea.islandLabel,
                                  summary: twinSea.summary, failedNote: nil)
        view.render(doubled, theme: .dusk)
        view.render(doubled, theme: .dusk)
        view.render(twinSea, theme: .dusk)
        settle(view)
        let onStage = (view.stage.sublayers ?? []).filter { $0 !== view.island.container }
        check(onStage.count == view.nodes.count && view.nodes.count == 2
                && view.nodes.allSatisfy { node in onStage.contains { $0 === node.container } },
              "a sea that repeats an id leaves no ship behind: \(onStage.count) layers for \(view.nodes.count) ships",
              &ok)
    }

    // MARK: 7 - the route and the tags

    private static func checkTheRouteAndTheTags(_ ok: inout Bool) {
        print("\n-- the route's words never overlap, and a long name is cut in the middle --")
        let widths: [CGFloat] = [26, 25, 36, 40]
        for (width, now) in [(214, 2), (169, 1), (150, 3)] as [(CGFloat, Int)] {
            let origins = VegapunkRouteView.wordOrigins(widths: widths, width: width, now: now)
            let frames = zip(origins, widths).compactMap { x, w in x.map { (start: $0, end: $0 + w) } }
            let apart = zip(frames, frames.dropFirst()).allSatisfy { $1.start - $0.end >= VegapunkRouteView.wordGap - 0.01 }
            check(frames.count == 4 && apart && frames.first!.start >= 0 && frames.last!.end <= width + 0.01,
                  "at \(width)pt every word is drawn, apart and inside: \(frames)", &ok)
        }
        // A wide first word at the left edge. The four fit (60 + 20 + 20 + 20
        // and three gaps is 132pt in 140pt), but centred under its stop the
        // second word would start inside the first, so the words after it
        // have to move right. Pulling words left alone would push the first
        // past the edge and leave one word.
        let lead: [CGFloat] = [60, 20, 20, 20]
        let leadCentres = VegapunkRouteView.centres(width: 140, count: 4)
        check(leadCentres[1] - lead[1] / 2 < lead[0] + VegapunkRouteView.wordGap
                && lead.reduce(0, +) + 3 * VegapunkRouteView.wordGap <= 140,
              "fixture: the words fit, and centred the second starts inside the first", &ok)
        let leading = VegapunkRouteView.wordOrigins(widths: lead, width: 140, now: 0)
        let leadFrames = zip(leading, lead).compactMap { x, w in x.map { (start: $0, end: $0 + w) } }
        check(leadFrames.count == 4 && leadFrames.first?.start == 0
                && zip(leadFrames, leadFrames.dropFirst()).allSatisfy { $1.start - $0.end >= VegapunkRouteView.wordGap - 0.01 }
                && (leadFrames.last?.end ?? .infinity) <= 140.01,
              "a wide first word that fits keeps every word, apart and inside: \(leading)", &ok)
        let tight = VegapunkRouteView.wordOrigins(widths: widths, width: 90, now: 1)
        check(tight.enumerated().allSatisfy { ($0.offset == 1) == ($0.element != nil) },
              "too narrow for four words, only the stop the task is at keeps its word: \(tight)", &ok)

        let route = VegapunkRouteView(frame: NSRect(x: 0, y: 0, width: 214, height: 30))
        route.route = VegapunkRoute(now: 2)
        let drawn = route.debugWordFrames.compactMap { $0 }
        check(drawn.count == 4 && zip(drawn, drawn.dropFirst()).allSatisfy { $1.minX - $0.maxX >= VegapunkRouteView.wordGap - 0.01 },
              "drawn in the card's width, the four words are apart: \(drawn.map(\.minX))", &ok)

        let font = NSFont.systemFont(ofSize: HelmType.scaled(11), weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let name = "grandline-vegapunk-phase0"
        let cut = VegapunkShipNode.fitted(name, attributes: attributes, width: VegapunkShipNode.tagTextWidth)
        let cutWidth = NSAttributedString(string: cut, attributes: attributes).size().width
        let parts = cut.components(separatedBy: "\u{2026}")
        check(NSAttributedString(string: name, attributes: attributes).size().width > VegapunkShipNode.tagTextWidth,
              "fixture: the name really is wider than a tag", &ok)
        check(cutWidth <= VegapunkShipNode.tagTextWidth && parts.count == 2 && name.hasPrefix(parts[0])
                && name.hasSuffix(parts[1]) && parts[0].count >= parts[1].count && parts[1].count >= 3,
              "a long name keeps both ends and loses its middle: \(cut)", &ok)
        check(VegapunkShipNode.fitted("opus-5.5", attributes: attributes, width: VegapunkShipNode.tagTextWidth)
                == "opus-5.5", "a short name is left whole", &ok)

        print("\n-- the tags each sea keeps --")
        let table: [(lit: Bool, call: Bool, small: Bool, crowded: Bool, VegapunkShipNode.Tag)] = [
            (false, false, false, false, .full), (false, true, false, false, .full),
            (false, false, false, true, .hidden), (false, true, false, true, .full), (true, false, false, true, .full),
            (false, false, true, false, .hidden), (false, true, true, false, .callOnly), (true, false, true, false, .full),
            (true, true, true, true, .full),
        ]
        for row in table {
            let tag = VegapunkSceneView.tag(lit: row.lit, call: row.call, small: row.small, crowded: row.crowded)
            check(tag == row.4, "lit \(row.lit), call \(row.call), small \(row.small), crowded \(row.crowded): \(tag)", &ok)
        }
    }

    // MARK: 8 - the layer tree

    private static func checkTheLayerTree(_ ok: inout Bool) {
        print("\n-- the layer tree, with no window: depth, tags, marks, elements --")
        guard let sea = fullSea(&ok) else { return }
        let view = scene(sea)
        guard let geometry = view.geometry else {
            fail("the sea never laid out", &ok)
            return
        }
        check(abs(geometry.orbitWidth - 440 / VegapunkSceneView.aspect) < 0.01
                && abs(view.island.drawnFrame.midX - 380) <= 1,
              "a wide sea keeps its orbit to the height's 16:10.4 and centred: "
                + "\(geometry.orbitWidth), island at \(view.island.drawnFrame.midX)", &ok)
        check(view.island.container.zPosition == VegapunkIslandNode.depth, "the island sits at its depth", &ok)
        for node in view.nodes {
            let near = sin(node.angle * .pi / 180) > 0
            let lane = geometry.lane(node.ship.lane)
            let onLane = VegapunkShipNode.point(node.angle, on: lane)
            check(node.container.zPosition == (near ? VegapunkShipNode.frontDepth : VegapunkShipNode.backDepth)
                    && hypot(node.container.position.x - onLane.x, node.container.position.y - onLane.y) < 0.01,
                  "\(node.id) at \(node.angle) degrees is on its lane and \(near ? "in front of" : "behind") the island",
                  &ok)
        }
        check(view.nodes.allSatisfy { $0.tagMode == .full && !$0.tag.isHidden },
              "a roomy sea of four writes every name", &ok)
        check(node(view, unknownLane)?.picture.contents != nil && node(view, unknownLane)?.wake.isHidden == true
                && node(view, phase0)?.wake.isHidden == false && node(view, lockFix)?.ring.isHidden == false
                && node(view, scout)?.markDisc.isHidden == false && node(view, phase0)?.markDisc.isHidden == true,
              "a wake for working, a ring for a call, a mark for done, and none of them for the outline", &ok)

        view.light(scout)
        check(node(view, scout)?.isLit == true && node(view, scout)?.brackets.isHidden == false
                && view.nodes.filter(\.isLit).count == 1,
              "the picked row's ship, and only it, wears the corners", &ok)
        view.light(nil)
        check(view.nodes.allSatisfy { !$0.isLit }, "and loses them when nothing is picked", &ok)

        view.setFrameSize(NSSize(width: 296, height: 300))
        settle(view)
        let tags = view.nodes.map { "\($0.id)=\($0.tagMode)" }
        check(node(view, lockFix)?.tagMode == .callOnly && node(view, lockFix)?.tag.isHidden == false
                && view.nodes.filter { $0.id != lockFix }.allSatisfy { $0.tag.isHidden },
              "a small sea keeps only the call's needs you: \(tags)", &ok)
        view.light(phase0)
        check(node(view, phase0)?.tagMode == .full && node(view, phase0)?.tag.isHidden == false,
              "and the picked row's ship its name", &ok)

        if let twelve = workingSea(12) {
            let crowd = scene(twelve)
            check(crowd.nodes.allSatisfy { $0.tag.isHidden }, "a roomy sea of twelve is a crowd: no names", &ok)
        }

        print("\n-- what VoiceOver reads and presses --")
        check(view.accessibilityLabel() == sea.summary && view.accessibilityRole() == .group,
              "the sea is a group that reads its summary", &ok)
        let elements = view.debugElements
        // In typed steps: a literal joined by `+` inside one long `&&` chain
        // grows expensive for Swift 6.1's type checker (CI's compiler).
        var targets: [String] = [VegapunkSceneView.islandTarget]
        targets.append(contentsOf: sea.ships.map(\.id))
        let island = elements.first
        let islandReads = island?.accessibilityLabel() == sea.islandLabel && island?.accessibilityRole() == .image
        let shipsRead = zip(elements.dropFirst(), sea.ships).allSatisfy {
            $0.accessibilityLabel() == $1.accessibilityLabel && $0.accessibilityRole() == .button }
        check(elements.map(\.target) == targets && islandReads && shipsRead,
              "the island is an image and every ship a button, each with its words", &ok)
        check(elements.allSatisfy { $0.accessibilityParent() as? VegapunkSceneView === view },
              "each element's parent is the sea", &ok)
        check(elements.first?.accessibilityPerformPress() == false && view.pinnedID == nil,
              "the island is not a button", &ok)
        check(elements.last?.accessibilityPerformPress() == true && view.pinnedID == unknownLane
                && view.card.debugTaskID == "grandline-unknown-lane",
              "VoiceOver's press on a ship pins its card", &ok)
        check(view.accessibilityChildren()?.contains { ($0 as AnyObject) === view.card } == true,
              "and the open card is read after the ships", &ok)
        view.pin(nil)
        check(view.card.isHidden && view.accessibilityChildren()?.contains { ($0 as AnyObject) === view.card } == false,
              "a card let go is gone, and out of what VoiceOver reads", &ok)
    }

    private static func checkTheCardsPlace(_ ok: inout Bool) {
        print("\n-- the card: at the corner, docked in a narrow sea, never over its ship --")
        let size = CGSize(width: 238, height: 180)
        let bounds = CGRect(x: 0, y: 0, width: 760, height: 440)
        let corner = VegapunkSceneView.cardFrame(size: size, in: bounds, docked: false, avoiding: nil)
        check(corner == CGRect(x: 512, y: 250, width: 238, height: 180), "the top-right corner: \(corner)", &ok)
        let underCorner = CGRect(x: 600, y: 300, width: 50, height: 44)
        check(VegapunkSceneView.cardFrame(size: size, in: bounds, docked: false, avoiding: underCorner).minX == 10,
              "a ship under the corner sends the card to the top-left", &ok)
        let narrow = CGRect(x: 0, y: 0, width: 296, height: 300)
        let docked = VegapunkSceneView.cardFrame(size: CGSize(width: 276, height: 150), in: narrow, docked: true,
                                                 avoiding: CGRect(x: 100, y: 200, width: 40, height: 35))
        let raised = VegapunkSceneView.cardFrame(size: CGSize(width: 276, height: 150), in: narrow, docked: true,
                                                 avoiding: CGRect(x: 100, y: 40, width: 40, height: 35))
        check(docked.minY == 10 && raised.maxY == 290, "docked along the foot, or the top for a ship below: "
                + "\(docked) \(raised)", &ok)
        check(VegapunkHoverCard.docks(inSea: 434) && !VegapunkHoverCard.docks(inSea: 436),
              "the card docks once 46% of the sea is under 200pt", &ok)
        let tall = CGSize(width: 276, height: 170)
        let middle = CGRect(x: 100, y: 100, width: 36, height: 32)
        let foot = CGRect(x: 10, y: 10, width: 276, height: 170), head = CGRect(x: 10, y: 120, width: 276, height: 170)
        check(foot.intersects(middle) && head.intersects(middle), "fixture: neither edge clears a ship mid-sea", &ok)
        let least = VegapunkSceneView.cardFrame(size: tall, in: narrow, docked: true, avoiding: middle)
        check(least == head, "a ship under both edges is under the top one less, so the card takes the top: \(least)", &ok)

        guard let sea = fullSea(&ok) else { return }
        checkTheCardsID(sea, &ok)
        for width: CGFloat in [760, 451, 296] {
            let view = scene(sea, size: NSSize(width: width, height: max(300, min(440, width * 0.65))))
            for ship in sea.ships {
                view.pin(ship.id)
                settle(view)
                guard let drawn = node(view, ship.id)?.drawnFrame else {
                    fail("\(ship.id) has no ship drawn at \(width)pt", &ok)
                    continue
                }
                let card = view.card.frame
                check(!view.card.isHidden && view.bounds.contains(card)
                        && view.card.docked == VegapunkHoverCard.docks(inSea: width)
                        && view.card.route.isHidden == (view.card.docked || ship.card.progress == nil),
                      "at \(width)pt, \(ship.id)'s card \(card) is inside the sea, docked only when narrow", &ok)
                if !view.card.docked {
                    check(!card.intersects(drawn), "at \(width)pt, \(ship.id)'s card \(card) stays clear of its ship "
                            + "\(drawn)", &ok)
                } else {
                    let other = CGRect(x: card.minX, y: card.minY == VegapunkHoverCard.inset
                                        ? view.bounds.height - VegapunkHoverCard.inset - card.height
                                        : VegapunkHoverCard.inset, width: card.width, height: card.height)
                    let area = { (frame: CGRect) -> CGFloat in
                        let overlap = frame.intersection(drawn)
                        return overlap.isNull ? 0 : overlap.width * overlap.height
                    }
                    check(area(card) <= area(other),
                          "at \(width)pt, \(ship.id)'s docked card takes the edge that covers less of it: "
                            + "\(area(card)) against \(area(other))", &ok)
                }
            }
        }
    }

    /// The task id beside the pill is never cut short: it breaks after a
    /// hyphen where two lines hold it that way, and anywhere otherwise.
    private static func checkTheCardsID(_ sea: VegapunkSea, _ ok: inout Bool) {
        guard let ship = sea.ships.first(where: { $0.id == phase0 }), let font = HelmType.code() as NSFont? else { return }
        let card = VegapunkHoverCard(frame: .zero)
        card.show(ship.card)
        func lay(_ width: CGFloat) {
            card.frame = NSRect(x: 0, y: 0, width: width, height: card.height(forWidth: width))
            card.layoutSubtreeIfNeeded()
        }
        func wide(_ text: String) -> CGFloat { NSAttributedString(string: text, attributes: [.font: font]).size().width }
        // 207pt is the corner card in an 860pt page, 238pt the widest, 276pt
        // the docked card at the page's floor.
        for width: CGFloat in [207, 238, 276] {
            lay(width)
            let column = card.debugIDFrame.width - 4
            let byHyphen = wide("grandline-vegapunk-") <= column
                || (wide("grandline-") <= column && wide("vegapunk-phase0") <= column)
            check(card.debugIDIsWhole, "at \(width)pt the whole id is drawn: \(card.debugIDFrame)", &ok)
            check(card.debugIDBreak == (byHyphen ? .byWordWrapping : .byCharWrapping),
                  "at \(width)pt the id breaks \(byHyphen ? "after a hyphen" : "anywhere"), as two lines allow", &ok)
        }
        lay(276)
        check(card.debugIDBreak == .byWordWrapping && wide("grandline-vegapunk-") <= card.debugIDFrame.width - 4,
              "fixture: docked, two lines hold the id at its hyphens, so it never breaks \"phase\" over a lone 0",
              &ok)
        lay(207)
        check(card.debugIDBreak == .byCharWrapping, "fixture: in the 860pt page's corner the id needs the "
                + "fallback, at \(card.debugIDFrame.width)pt", &ok)
    }

    // MARK: 9 - motion

    private static func checkMotion(_ ok: inout Bool) {
        print("\n-- motion: on screen, Pause motion, Reduce Motion, off screen, a pin --")
        guard let sea = fullSea(&ok) else { return }
        let view = scene(sea)
        check(view.stage.superlayer != nil, "fixture: the stage hangs in the canvas, where the count starts", &ok)
        check(animations(in: view) == 0, "a sea not yet on screen holds still", &ok)
        view.setActive(true)
        func sailing() -> [String] { view.nodes.filter { $0.container.animation(forKey: VegapunkShipNode.Key.place) != nil }.map(\.id) }
        func running() -> Bool {
            node(view, phase0)?.wake.animation(forKey: VegapunkShipNode.Key.wake) != nil
                && node(view, lockFix)?.ring.animation(forKey: VegapunkShipNode.Key.beacon) != nil
                && view.island.eyes.allSatisfy { $0.animation(forKey: VegapunkIslandNode.Key.blink) != nil }
        }
        check(sailing() == [phase0, lockFix] && running(),
              "on screen, the working ship and the call sail, and the wake, the beacon and the blink run: \(sailing())",
              &ok)
        // Every "holds still" below counts to zero, so the count must see the
        // loops that run now, or each of those checks passes whatever runs.
        check(animations(in: view) > 0, "fixture: the count sees the loops that run (\(animations(in: view)))", &ok)
        if let place = node(view, phase0)?.container.animation(forKey: VegapunkShipNode.Key.place),
           let blink = view.island.eyes[0].animation(forKey: VegapunkIslandNode.Key.blink),
           let wake = node(view, phase0)?.wake.animation(forKey: VegapunkShipNode.Key.wake),
           let beacon = node(view, lockFix)?.ring.animation(forKey: VegapunkShipNode.Key.beacon),
           let outer = node(view, lockFix).flatMap({ _ in view.nodes.first { $0.ship.lane == 1 } }) {
            check(place.duration == HelmMotion.Loop.innerLane && blink.duration == HelmMotion.Loop.blink
                    && wake.duration == HelmMotion.Loop.wake && beacon.duration == HelmMotion.Loop.beacon
                    && outer.ship.lane == 1,
                  "every period is a HelmMotion.Loop token", &ok)
            check([place, blink, wake, beacon].allSatisfy { $0.preferredFrameRateRange.maximum <= 30 },
                  "and no loop asks for more than 30 frames a second", &ok)
        } else {
            fail("a loop is missing, so its period cannot be read", &ok)
        }

        view.motionPaused = true
        check(animations(in: view) == 0 && view.nodes.allSatisfy { !$0.isSailing },
              "Pause motion holds every ship, light and loop still", &ok)
        view.motionPaused = false
        check(sailing() == [phase0, lockFix] && running(), "and Resume lets it move again", &ok)

        HelmMotion.reducedOverrideForTests = true
        view.setActive(true)
        check(animations(in: view) == 0, "Reduce Motion holds it still", &ok)
        HelmMotion.reducedOverrideForTests = false
        view.setActive(true)
        check(sailing() == [phase0, lockFix] && running(), "and it moves again when Reduce Motion is off", &ok)

        view.setActive(false)
        check(animations(in: view) == 0, "off screen it holds still (GL-13)", &ok)
        view.setActive(true)

        view.pin(scout)
        check(sailing().isEmpty && running(), "a pinned card stops the ships alone; the loops run on", &ok)
        view.pin(nil)
        check(sailing() == [phase0, lockFix], "and the ships sail on when it is let go", &ok)

        print("\n-- a ship stopped mid-turn holds where it is drawn --")
        guard let ship = sea.ships.first(where: { $0.id == phase0 }), let geometry = view.geometry else { return }
        let lone = VegapunkShipNode(ship: ship)
        let lane = geometry.lane(0)
        lone.place(on: lane, width: geometry.shipWidth, now: 100)
        let start = lone.angle
        lone.setSailing(true, now: 100)
        lone.setSailing(false, now: 100 + lane.period / 4)
        let expected = VegapunkShipNode.normalised(start + lane.direction * 90)
        let at = VegapunkShipNode.point(expected, on: lane)
        check(abs(lone.angle - expected) < 0.001 && hypot(lone.container.position.x - at.x, lone.container.position.y - at.y) < 0.01
                && lone.container.animationKeys() == nil,
              "a quarter of a turn on, it holds at \(lone.angle) degrees, expected \(expected)", &ok)
        check(abs(lone.artGroup.transform.m11) >= VegapunkShipNode.parkedFacing - 0.001,
              "a still ship never parks edge-on: facing \(lone.artGroup.transform.m11)", &ok)
    }

    private static func checkTheFirstMatesLoops(_ ok: inout Bool) {
        print("\n-- the first mate: idle blinks, listening pulses, working steams --")
        let island = VegapunkIslandNode()
        island.place(at: CGPoint(x: 200, y: 150), size: CGSize(width: 260, height: 222), scale: 2)
        let palette = VegapunkScenePalette.forTheme(.daylight)
        island.setLoops(true, now: 10)
        let cases: [(VegapunkSea.FirstMate, Bool, String)] = [(.idle, false, "blink"), (.listening, false, "listen"),
                                                              (.working, false, "steam"), (.working, true, ""),
                                                              (.notKnown, false, "")]
        for (state, greyed, loop) in cases {
            island.render(firstMate: state, lights: .count(1), greyed: greyed, palette: palette, themeID: "daylight")
            let blinks = island.eyes.allSatisfy { $0.animation(forKey: VegapunkIslandNode.Key.blink) != nil }
            let listens = island.arcs.allSatisfy { $0.animation(forKey: VegapunkIslandNode.Key.listen) != nil }
            let steams = island.puffs.allSatisfy { $0.animation(forKey: VegapunkIslandNode.Key.steam) != nil }
            let shown = (blinks ? "blink" : "") + (listens ? "listen" : "") + (steams ? "steam" : "")
            check(shown == loop && island.arcs.allSatisfy { $0.isHidden == (island.shownState != .listening) }
                    && island.puffs.allSatisfy { $0.isHidden == (island.shownState != .working) }
                    && island.lids.allSatisfy { $0.isHidden == (island.shownState != .working) },
                  "\(state)\(greyed ? ", greyed" : ""): runs \(shown), expected \(loop)", &ok)
        }
        island.setLoops(false, now: 20)
        check(island.eyes.allSatisfy { $0.animationKeys() == nil } && island.arcs.allSatisfy { $0.animationKeys() == nil }
                && island.puffs.allSatisfy { $0.animationKeys() == nil },
              "held still, the first mate keeps the still frame", &ok)
    }

    // MARK: 10 - theme

    private static func checkTheThemeRepaintsAndRunsNothing(_ ok: inout Bool) {
        print("\n-- a theme change repaints the sea and runs nothing (GL-24) --")
        ThemeManager.shared.setTheme(.dusk)
        let home = VegapunkSnapshotSelfTest.makeHome(script: VegapunkSnapshotSelfTest.successScript)
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let runner = VegapunkSnapshotSelfTest.HeldRunner()
        let source = VegapunkSnapshotSource(home: { home }, runner: runner.run, timing: VegapunkSnapshotSelfTest.quick)
        let page = VegapunkController(source: source,
                                      drafts: VegapunkDraftStore(directory: home.appendingPathComponent("drafts")))
        _ = page.view
        page.viewWillAppear()
        check(page.debugSea == nil && page.debugScene.nodes.isEmpty, "before a read there is no sea", &ok)
        page.debugRefreshButton.performClick(nil)
        runner.complete(0, with: VegapunkSnapshotSelfTest.exited(VegapunkSnapshotSelfTest.fullJSON))
        VegapunkSnapshotSelfTest.spin { !source.isReading }
        check(!page.sceneSlot.isHidden && page.debugScene.nodes.count == 4, "a read draws the sea", &ok)
        let runs = runner.invocations.count
        let dusk = page.debugScene.debugWaterColors
        ThemeManager.shared.setTheme(.daylight)
        let daylight = VegapunkScenePalette.forTheme(.daylight)
        let water = page.debugScene.debugWaterColors
        check(page.debugScene.theme.id == HelmTheme.daylight.id && water.count == 3
                && same(water.first, daylight.seaA) && same(water.last, daylight.seaC)
                && !same(dusk.first, daylight.seaA),
              "the water repaints in the new theme's blues", &ok)
        check(runner.invocations.count == runs, "and nothing ran: \(runner.invocations.count - runs) runs", &ok)
        ThemeManager.shared.setTheme(.dusk)
    }

    // MARK: 11 - smooth curves

    private static func checkTheSmoothCurves(_ ok: inout Bool) {
        print("\n-- the SVG path's smooth curves --")
        func elements(_ d: String) -> [String] {
            var out: [String] = []
            SVGPath.cgPath(d).applyWithBlock { element in
                let e = element.pointee
                let count: Int
                switch e.type {
                case .moveToPoint, .addLineToPoint: count = 1
                case .addQuadCurveToPoint: count = 2
                case .addCurveToPoint: count = 3
                default: count = 0
                }
                let points = (0..<count).map { String(format: "%.3f,%.3f", e.points[$0].x, e.points[$0].y) }
                out.append("\(e.type.rawValue) " + points.joined(separator: " "))
            }
            return out
        }
        let pairs: [(String, String, String)] = [
            ("S reflects the last control point", "M0 0C1 2 3 4 5 6S9 10 11 12", "M0 0C1 2 3 4 5 6C7 8 9 10 11 12"),
            ("s is relative", "M0 0C1 2 3 4 5 6s4 4 6 6", "M0 0C1 2 3 4 5 6C7 8 9 10 11 12"),
            ("S after S reflects the S", "M0 0C1 2 3 4 5 6S9 10 11 12S15 16 17 18",
             "M0 0C1 2 3 4 5 6C7 8 9 10 11 12C13 14 15 16 17 18"),
            ("S after a line starts at the point", "M2 2L4 4S5 6 7 8", "M2 2L4 4C4 4 5 6 7 8"),
            ("S first starts at the point", "M2 2S5 6 7 8", "M2 2C2 2 5 6 7 8"),
        ]
        for (name, smooth, explicit) in pairs {
            check(elements(smooth) == elements(explicit) && !elements(smooth).isEmpty,
                  "\(name): \(elements(smooth))", &ok)
        }
    }

    // MARK: 12 - source guard

    /// The sea's files, whose every loop takes its period from
    /// `HelmMotion.Loop`.
    static let seaFiles = ["VegapunkSceneView.swift", "VegapunkShipNode.swift", "VegapunkIslandNode.swift",
                           "VegapunkSceneArt.swift", "VegapunkHoverCard.swift", "VegapunkSceneModel.swift"]

    private static func checkTheLoopsTakeTokens(_ ok: inout Bool) {
        print("\n-- source guard: the sea's loops take HelmMotion.Loop periods --")
        guard let root = SelfTestSources.appSourceDirectory() else {
            fail("the app's sources could not be found, so the guard cannot run", &ok)
            return
        }
        var durations = 0, periods = 0
        for file in seaFiles {
            guard let text = try? String(contentsOf: root.appendingPathComponent(file), encoding: .utf8) else {
                fail("\(file) could not be read", &ok)
                continue
            }
            for (number, line) in text.components(separatedBy: "\n").enumerated() {
                let code = line.components(separatedBy: "//").first ?? line
                for match in Self.matches(#"\.duration\s*=\s*([^\n]+)"#, in: code) {
                    durations += 1
                    let value = match.trimmingCharacters(in: .whitespaces)
                    check(value.hasPrefix("HelmMotion.Loop.") || value == "period",
                          "\(file):\(number + 1) sets a duration to \(value)", &ok)
                }
                for match in Self.matches(#"\bperiod:\s*([^,)\n]+)"#, in: code) {
                    let value = match.trimmingCharacters(in: .whitespaces)
                    if value == "CFTimeInterval" { continue }
                    periods += 1
                    check(value.contains("HelmMotion.Loop.") || value == "lane.period",
                          "\(file):\(number + 1) passes a period of \(value)", &ok)
                }
            }
        }
        check(durations >= 4 && periods >= 8,
              "fixture: the guard read the sea's loops (\(durations) durations, \(periods) periods)", &ok)
    }

    static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }
}

#endif
