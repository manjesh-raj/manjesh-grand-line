// Grand Line - native macOS app.
//
// Vegapunk, Phase 2: the sea, headless (`FM_RUN_VEGAPUNK_SCENE_TESTS`). The
// window-backed half - real pointer and key events, frames at the runner's
// scale, the toolbar button and the motion gate - is
// `VegapunkSceneWindowChecks`, which `FM_RUN_VEGAPUNK_VIEW_TESTS` runs.
//
// What it pins:
//
//  1. **The fixture's sea**: one ship for each live crewmate, in its row's
//     order and with its row's id, the torn-down lane left out, each look
//     from the crew state, the ring and berth each look gives it, three
//     lights for three calls, the words under each
//     hull, the card's rows, and what VoiceOver reads for the sea, the
//     island and each ship.
//  2. **Effort and model**: firstmate's effort words to sails, a word the
//     sails cannot show written out, nothing read as not known, and both
//     keys decoded when the snapshot carries them. Where it does not, both
//     come from the task's meta file, through the source's real read: the
//     last `key=` line, a snapshot's own key kept, and no id outside a plain
//     slug and no link followed. An effort still not known flies a painted
//     sail with a question mark, never the dashed one a working ship wore.
//  3. **Every look**, a remote task and a herdr one. A question or a live
//     hold outranks the crew state, and nothing that is not known is ever
//     drawn working (GL-14). A paused crewmate is a faded ghost with its
//     label. A torn-down one, a row with no crewmate, a held call and a
//     queued item are no ships at all.
//  4. **The lights**: none, some, six, past six all six lit and no number
//     on the island (the captain took its badge off; VoiceOver reads the
//     total), and a failed read dashed rather than six dark lights.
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
//  8b. **Rings and berths** (the water-flow board's option A): each look's
//     ring, a call at the front of the inner ring, done ships at the home
//     berth, blocked, failed and paused ships at anchor, and the working
//     lane's ships spread evenly. A re-read moves no ship whose mooring is
//     the same, a failed read moves none, and a ship that joins takes the
//     working lane's widest gap. A change of state sails the ship to its new
//     berth in one transit, a new ship sails in, a gone ship spirals out and
//     stays on the stage until its leave ends, and each is a jump while the
//     sea may not move.
//  8c. **The water**: the sea's own shallows, the glow for the calls
//     waiting, the inner ring's dots only while a call waits, every water
//     loop on `HelmMotion.Loop` periods, the flecks as fast as a ship, and
//     each lamp's reflection, hidden for a ship with no lamp.
//  9. **Motion**: loops run on screen with `HelmMotion.Loop` periods at no
//     more than 30 frames a second, and Pause motion, Reduce Motion and off
//     screen each hold every loop still. Only a working ship sails. A pinned
//     ship stops the ships alone.
//     A ship stopped mid-turn holds where it is drawn. The first mate's three
//     states each run their own loop.
// 10. **Theme (GL-24)**: a theme change repaints the sea and runs nothing.
// 11. **The SVG path's smooth curves** (`S`, `s`), which the sea's art is the
//     first to use, against their explicit equivalents.
// 12. **Source guard**: every loop in the sea's files takes its period from
//     `HelmMotion.Loop`, never a number.
//
// Phase 6 added the chart, the page's second view:
//
// 13. **Its islands**: one a project, the busiest kept past six, the rest
//     on Other projects, a ship with no project on an island of its own,
//     and no call counted under a failed read (GL-14).
// 14. **The Log Pose**: the oldest call by its hold time or firstmate's day
//     count, the first call when none carries an age, a tie to the call
//     higher in the list, and "not known" with the needle at rest when the
//     read failed.
// 15. **The layout**, for five fleets at six sizes from the page's 300pt
//     floor to its widest: every hull on the paper, off its island and
//     clear of every other hull, each tag on the side away from its island,
//     and every label under its island and the tags beside it.
// 16. **The words**: a halo of paper under every island's name, which sits
//     over the grid and the routes and under the ships. No label overlaps
//     another, no tag covers its island's words, and a long name by the
//     paper's edge slides along rather than run off it.
// 17. **The view**: picking an island, pinning a ship, the Log Pose's press,
//     the needle, VoiceOver's order, the dashed coast, the paint for both
//     registers, and nothing animating. A source guard holds the chart's
//     files to no animation at all.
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
            checkTheFixturesSea, checkAShipAsksInAHeadline, checkEffortAndModel, checkTheMetaFile, checkEveryLook,
            checkTheLights, checkAFailedRead,
            checkTheBounds, checkTheRouteAndTheTags, checkTheLayerTree, checkTheBerths, checkTheTransits,
            checkMovesInTheSea, checkLeavingShips, checkTheWater, checkNoShipRestsBehindTheDome,
            checkTheCardsPlace,
            checkMotion, checkShipsHaveDepth,
            checkTheFirstMatesLoops, checkTheThemeRepaintsAndRunsNothing, checkTheSmoothCurves,
            checkTheLoopsTakeTokens, checkTheChartsIslands, checkTheLogPose, checkTheChartsLayout,
            checkTheChartsWords, checkTheChartsMarks, checkTheChartRunsNoLoops,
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

    /// The fixture's task behind a ship id.
    static func snapshot(for shipID: String) -> VegapunkFleetSnapshot.CrewTask? {
        let id = String(shipID.dropFirst("flight:".count))
        return VegapunkSnapshotSelfTest.fullSnapshot()?.task(id: id)
    }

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

    /// `sea` with each ship given the look, ring and angle of `places`, in
    /// turn: a sea's berths placed by hand.
    static func moored(_ sea: VegapunkSea, _ places: [(VegapunkShip.Look, Int, Double)]) -> VegapunkSea {
        let ships = zip(sea.ships, places).map { ship, place in
            VegapunkShip(id: ship.id, taskID: ship.taskID, look: place.0, effort: ship.effort, label: ship.label,
                         project: ship.project, lane: place.1, startAngle: place.2, card: ship.card,
                         accessibilityLabel: ship.accessibilityLabel)
        }
        return VegapunkSea(ships: ships, hiddenShips: sea.hiddenShips, lights: sea.lights, firstMate: sea.firstMate,
                           readFailed: sea.readFailed, islandLabel: sea.islandLabel, summary: sea.summary,
                           failedNote: sea.failedNote)
    }

    /// A sea of the ships `crew` names, each an id and its crew state, with
    /// a question asked by each id in `asking`, in the crew's order.
    static func crewSea(_ crew: [(String, String)], asking: Set<String> = []) -> VegapunkSea? {
        let asked = #", "hints": {"open_decisions": [{"key": "k", "summary": "Which one?"}]}"#
        let tasks = crew.map { task($0.0, $0.1, asking.contains($0.0) ? asked : "") }
        guard let snapshot = snapshot(crew.map { record($0.0) }, tasks) else { return nil }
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

    /// A layer's contents, when they are an image.
    static func image(_ contents: Any?) -> CGImage? {
        guard let contents, CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else { return nil }
        return (contents as! CGImage)  // swiftlint:disable:this force_cast
    }

    /// The sum of a picture's alpha, as a share of its pixels: how much ink
    /// it lays down.
    static func inkCoverage(_ image: CGImage) -> Double {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data),
              image.bitsPerPixel == 32 else { return 0 }
        let row = image.bytesPerRow, width = image.width, height = image.height
        let alphaFirst = [CGImageAlphaInfo.premultipliedFirst, .first, .noneSkipFirst]
            .contains(CGImageAlphaInfo(rawValue: image.bitmapInfo.rawValue & CGBitmapInfo.alphaInfoMask.rawValue))
        let little = image.bitmapInfo.contains(.byteOrder32Little)
        let offset = alphaFirst == little ? 3 : 0
        var total = 0
        for y in 0..<height {
            for x in 0..<width { total += Int(bytes[y * row + x * 4 + offset]) }
        }
        return Double(total) / Double(255 * max(1, width * height))
    }

    /// Every word a layer tree writes: its text layers that show a string.
    static func writing(under layer: CALayer) -> [String] {
        var found: [String] = []
        if let text = layer as? CATextLayer, !text.isHidden {
            let words = (text.string as? NSAttributedString)?.string ?? (text.string as? String) ?? ""
            if !words.isEmpty { found.append(words) }
        }
        for sublayer in layer.sublayers ?? [] where !sublayer.isHidden { found += writing(under: sublayer) }
        return found
    }

    /// Whether two pictures of one size differ anywhere.
    static func differ(_ a: CGImage, _ b: CGImage) -> Bool {
        guard a.width == b.width, a.height == b.height, let x = a.dataProvider?.data,
              let y = b.dataProvider?.data else { return true }
        return x as Data != y as Data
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
        check(sea.ships.map(\.id) == [phase0, scout, lockFix],
              "one ship for each live crewmate, in its row's order: \(sea.ships.map(\.id))", &ok)
        check(snapshot(for: unknownLane).map(VegapunkSceneModel.isTornDown) == true
                && !sea.ships.contains { $0.id == unknownLane },
              "the lane whose worktree is gone is torn down, and is no ship", &ok)
        check(sea.ships.map(\.look) == [.working, .done, .needsYou],
              "working, done and a question: \(sea.ships.map(\.look))", &ok)
        check(sea.ships.map(\.isSailing) == [true, false, false], "only the working ship sails", &ok)
        check(sea.ships.map(\.lane) == [1, 0, 0] && sea.ships.map(\.startAngle) == [28, 152, 90],
              "the working ship on the working lane, the done one at the home berth, and the call at the "
                + "front of the inner ring: \(sea.ships.map(\.lane)) \(sea.ships.map(\.startAngle))", &ok)
        check(sea.lights == .count(3) && sea.lights.lit == 3,
              "three lights for the badge's three calls: \(sea.lights)", &ok)
        // FA-UI-07 of the 2026-12-23 review: the hull carries the task's
        // short name, its id less the project's prefix, never the model.
        check(sea.ships.map(\.label) == ["vegapunk-phase0", "energy-scout", "lock-fix"]
                && VegapunkSceneModel.shortName("grandline-lock-fix", project: "Grand Line") == "lock-fix"
                && VegapunkSceneModel.shortName("lock-fix", project: "grand-line") == "lock-fix"
                && VegapunkSceneModel.shortName("other-lock-fix", project: "grand-line") == "other-lock-fix"
                && VegapunkSceneModel.shortName("grandline-", project: "grand-line") == "grandline-",
              "FA-UI-07: the hull carries the task's short name: "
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
        check(sea.summary == "3 ships at sea: 1 needs you, 1 working, 1 done.",
              "the sea's VoiceOver summary: \(sea.summary)", &ok)
        check(sea.islandLabel == "Egghead dome island. The first mate is idle. "
                + "3 of 6 lights are lit, one for each call waiting on you.",
              "the island's VoiceOver label: \(sea.islandLabel)", &ok)
        let spoken = sea.ships.first { $0.id == lockFix }?.accessibilityLabel ?? ""
        check(spoken.hasPrefix("grandline-lock-fix: Needs you. Asked: ")
                && spoken.hasSuffix("Effort not known. Project grand-line."),
              "a ship's VoiceOver label says its task, state, last words, effort and project: \(spoken)", &ok)
    }

    /// C18 of the card enhancements: a ship asks in its question's short
    /// headline, the words its row and its card lead with, never the whole
    /// question with its links.
    private static func checkAShipAsksInAHeadline(_ ok: inout Bool) {
        print("\n-- a ship asks in its question's headline (C18) --")
        let question = "Should the lock screen say Locked or Grand Line is locked?"
        let asked = "Lock copy is ready at http://127.0.0.1:4387/session/40124d7389a935ca. Pick one of the two."
        let json = VegapunkSnapshotSelfTest.fullJSON
        guard json.contains(question),
              let snapshot = VegapunkSnapshotSelfTest.decode(json.replacingOccurrences(of: question, with: asked)),
              let sea = VegapunkSceneModel.sea(from: .read(snapshot, at: readAt), clock: clock) else {
            return fail("fixture: the lock-fix question drifted", &ok)
        }
        let now = sea.ships.first { $0.id == lockFix }?.card.now
        check(now == "Asked: Lock copy is ready", "C18: the ship's Now row is the headline: \(now ?? "no ship")", &ok)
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
        check(a.label == "a" && a.card.model == "Claude Opus 5.5" && a.effort.sailCount == 3
                && a.accessibilityLabel.contains("Effort high, a frigate."),
              "FA-UI-07: a task with a model and an effort: its name under the hull, the model on its card, "
                + "three sails: \(a.label)", &ok)
        check(b.label == "b" && b.card.model == "Not known" && b.effort == .notKnown(word: nil),
              "keys of the wrong type read as not given, never as a guess", &ok)
        check(c.label == "c" && c.effort == .notKnown(word: nil),
              "a task with neither key: the id under the hull, effort not known", &ok)

        // The pill under the hull names the model as a person would.
        let names: [(String?, String?)] = [
            ("claude-opus-5-5", "Claude Opus 5.5"), ("claude-fable-5-2", "Claude Fable 5.2"),
            ("claude-sonnet-4-5-20250929", "Claude Sonnet 4.5"), ("opus", "Claude Opus"), ("opus[1m]", "Claude Opus"),
            ("anthropic/claude-haiku-5-5", "Claude Haiku 5.5"), ("opus-5.5", "Claude Opus 5.5"),
            ("Claude-Opus-5-5", "Claude Opus 5.5"), ("gpt-5-codex", "GPT-5 Codex"), ("glm-4.6", "GLM-4.6"),
            ("gemini-2.5-pro", "Gemini 2.5 Pro"), ("some-model", "some-model"), ("default", nil), ("-", nil),
            ("", nil), ("  ", nil), (nil, nil),
        ]
        for (raw, expected) in names {
            let shown = VegapunkModelName.display(raw)
            check(shown == expected, "the model \(String(describing: raw)) reads \(String(describing: shown))", &ok)
        }
    }

    // MARK: 2b - the meta file, and the sail of an effort not known

    /// `fm-fleet-snapshot.sh` copies no model or effort, so the source reads
    /// both from the task's meta file. Entered where a real read enters: a
    /// refresh, the runner's answer, the decode queue.
    private static func checkTheMetaFile(_ ok: inout Bool) {
        print("\n-- model and effort from the meta file, read only, where the snapshot has none --")
        let parsed = VegapunkTaskMeta.values(in: "kind=ship\nmodel=claude-sonnet-5-5\neffort=high\nxeffort=low\n"
                                                 + " effort=low\nmodel=claude-opus-5-5\neffort= max \n")
        check(parsed.model == "claude-opus-5-5" && parsed.effort == "max",
              "the last model= and effort= lines win, as fm_meta_get reads them: \(parsed)", &ok)
        let blank = VegapunkTaskMeta.values(in: "model=\neffort=  \n")
        check(blank.model == nil && blank.effort == nil, "an empty value is no value", &ok)

        let home = VegapunkSnapshotSelfTest.makeHome(script: "#!/bin/bash\nexit 99\n")
        defer { VegapunkSnapshotSelfTest.remove(home) }
        let state = home.appendingPathComponent("state")
        func write(_ name: String, _ text: String) {
            try? text.write(to: state.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        write("grandline-vegapunk-phase0.meta", "kind=ship\nmodel=claude-opus-5-5\neffort=max\n")
        write("grandline-energy-scout.meta", "kind=scout\neffort=high\neffort=low\n")
        write("elsewhere.meta", "model=claude-haiku-5-5\neffort=low\n")
        // A link in state/ is passed over, never followed.
        try? FileManager.default.createSymbolicLink(at: state.appendingPathComponent("grandline-lock-fix.meta"),
                                                    withDestinationURL: state.appendingPathComponent("elsewhere.meta"))
        let source = VegapunkSnapshotSource(
            home: { home }, runner: VegapunkSnapshotSelfTest.HeldRunner(
                answer: VegapunkSnapshotSelfTest.exited(VegapunkSnapshotSelfTest.fullJSON)).run,
            timing: VegapunkSnapshotSelfTest.quick)
        source.refresh()
        VegapunkSnapshotSelfTest.spin {
            if case .read = source.reading { return true }
            return false
        }
        guard case .read(let snapshot, _) = source.reading,
              let sea = VegapunkSceneModel.sea(from: source.reading, clock: clock) else {
            fail("the source never read the fixture: \(source.reading)", &ok)
            return
        }
        let ships = Dictionary(sea.ships.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let galleon = ships[phase0], sloop = ships[scout], linked = ships[lockFix]
        // Plain values: CI's compiler gives up on long chains of optionals.
        let galleonSails: Int = galleon?.effort.sailCount ?? 0
        let galleonClass: String = galleon?.effort.className ?? ""
        let galleonLabel: String = galleon?.label ?? "", galleonModel: String = galleon?.card.model ?? ""
        check(galleonSails == 4 && galleonClass == "Galleon" && galleonLabel == "vegapunk-phase0"
                && galleonModel == "Claude Opus 5.5",
              "a max-effort task's meta makes its ship a galleon with four sails, its model on its card: "
                + "\(String(describing: galleon?.effort)) \(galleon?.label ?? "-")", &ok)
        let sloopSails: Int = sloop?.effort.sailCount ?? 0, sloopLabel: String = sloop?.label ?? ""
        check(sloopSails == 1 && sloopLabel == "energy-scout",
              "a meta file with an effort and no model: its sails, and the task's name under the hull", &ok)
        let linkedEffort: VegapunkEffort? = linked?.effort
        let linkedModel: String? = snapshot.task(id: "grandline-lock-fix")?.model
        check(linkedEffort == VegapunkEffort.notKnown(word: nil) && linkedModel == nil,
              "a meta file that is a link is not followed", &ok)

        // A key the snapshot carries wins; a task id that is not a plain
        // slug reaches no file; past the cap nothing more is opened.
        guard let pair = Self.snapshot([], [#"{"id": "grandline-vegapunk-phase0", "model": "claude-sonnet-5-5"}"#,
                                            #"{"id": "../state/grandline-vegapunk-phase0"}"#]),
              pair.tasks.count == 2 else {
            fail("the two-task fixture did not decode", &ok)
            return
        }
        let filled = VegapunkTaskMeta.filling(pair.tasks, home: home)
        check(filled[0].model == "claude-sonnet-5-5" && filled[0].effort == "max",
              "the snapshot's own model is kept, and only the missing effort is filled", &ok)
        check(filled[1].model == nil && filled[1].effort == nil, "an id that is not a plain slug opens nothing", &ok)

        // The sail of an effort that is not known: painted like any sail,
        // with a question mark on it, never the dashed outline a working
        // ship wore in the captain's screenshot.
        let palette = VegapunkScenePalette.forTheme(.dusk)
        let unknown = VegapunkSceneArt.shipImage(effort: .notKnown(word: nil), look: .working, palette: palette,
                                                 pennant: palette.sail, width: 60, scale: 2)
        let low = VegapunkSceneArt.shipImage(effort: VegapunkEffort(raw: "low"), look: .working, palette: palette,
                                             pennant: palette.sail, width: 60, scale: 2)
        if let unknown, let low {
            let unknownInk = inkCoverage(unknown), lowInk = inkCoverage(low)
            check(unknownInk >= lowInk * 0.999 && differ(unknown, low),
                  "a working ship whose effort is not known flies a painted sail with a mark on it: "
                    + "ink \(unknownInk) against a sloop's \(lowInk), and not the sloop's picture", &ok)
        } else {
            fail("the ship pictures could not be drawn", &ok)
        }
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
        // Crewmates that are no ships: torn down (its worktree gone), and a
        // remote one whose worktree is on its own host, which is a ship.
        let gone = #", "paths": {"worktree": {"path": "/tmp/fm-gone", "present": false}}"#
        let remoteGone = #", "remote": {"host": "builder-2"}, "paths": {"worktree": {"path": "/srv/x", "present": false}}"#
        let herdr = #", "backend": "herdr""#
        let queuedHold = #"{"id": "held-call", "state": "queued", "structured": true, "title": "A held call", "#
            + #""hold_kind": "captain", "hold_bucket": "live", "captain_actionable": true, "hold_reason": "Pick""#
            + #"}"#
        let extraRecords = [record("n"), free, record("gone"), record("far"), record("hb"), queuedHold,
                            #"{"id": "next", "state": "queued", "structured": true, "title": "Next up"}"#]
        let extraTasks = [task("gone", "working", gone), task("far", "working", remoteGone),
                          task("hb", "working", herdr)]
        guard let snapshot = snapshot(rows.map { record($0.0, $0.1) } + extraRecords,
                                      rows.map { task($0.0, $0.2, $0.3) } + extraTasks),
              let sea = VegapunkSceneModel.sea(from: .read(snapshot, at: readAt), clock: clock) else {
            fail("the looks fixture gave no sea", &ok)
            return
        }
        let ships = Dictionary(uniqueKeysWithValues: sea.ships.compactMap { ship in ship.taskID.map { ($0, ship) } })
        check(sea.ships.count == rows.count + 2, "every live crewmate is a ship: \(sea.ships.count)", &ok)
        check(ships["gone"] == nil && ships["far"]?.look == .working && ships["hb"]?.look == .working,
              "a torn-down crewmate is no ship, and a remote and a herdr one are", &ok)
        check(ships["held-call"] == nil && ships["next"] == nil && ships["n"] == nil,
              "a held call, a queued item and a row with no crewmate are no ships", &ok)
        for (id, _, _, _, expected) in rows {
            let look = ships[id].map { "\($0.look)" }
            check(look == expected, "\(id): \(look ?? "no ship"), expected \(expected)", &ok)
        }
        check(sea.ships.filter(\.isSailing).compactMap(\.taskID).sorted() == ["far", "hb", "w"],
              "only working ships sail: a call waits at the front of the inner ring", &ok)
        check(ships["b"]?.card.now == "detail of b" && ships["f"]?.card.stateTone == .alarm,
              "a stopped ship's card gives its reason first, and failed is the alarm tone", &ok)
        check(ships["q"]?.card.now == "Asked: Which one?" && ships["h"]?.card.now == "Waiting on you: Pick one",
              "a question and a live hold each say what is asked", &ok)
        check(ships["o"]?.card.state == "Mystery" && ships["o"]?.card.stateTone == .attention,
              "a state firstmate has no word for is written as given, and is not known", &ok)
        check(ships["r"]?.card.now.hasPrefix("Runs on builder-1.") == true && ships["r"]?.label == "r ?",
              "a remote task says where it runs: \(String(describing: ships["r"]?.card.now))", &ok)
        let notKnown = ["u", "o", "r"].compactMap { ships[$0] }
        check(notKnown.count == 3 && notKnown.allSatisfy { $0.look == .unknown && !$0.isSailing },
              "nothing that is not known is drawn working or sails (GL-14)", &ok)

        // A paused crewmate is drawn: a faded ghost, its pause mark and its
        // label, still. In a roomy sea, since a crowd writes no names at all.
        guard let pair = Self.snapshot([record("p"), record("w")], [task("p", "paused"), task("w", "working")]),
              let calm = VegapunkSceneModel.sea(from: .read(pair, at: readAt), clock: clock) else {
            fail("the paused fixture gave no sea", &ok)
            return
        }
        let view = scene(calm)
        let paused = node(view, "flight:p"), working = node(view, "flight:w")
        check(ships["p"]?.look == .paused && ships["k"]?.look == .paused && ships["p"]?.isSailing == false,
              "paused and parked are a paused ship, still", &ok)
        check(paused?.picture.contents != nil && paused?.markDisc.isHidden == false && paused?.wake.isHidden == true
                && paused?.tag.isHidden == false && working?.markDisc.isHidden == true,
              "a paused ship is drawn with its pause mark and its label, and no wake", &ok)
        if let ghost = image(paused?.picture.contents), let ship = image(working?.picture.contents) {
            let ghostInk = inkCoverage(ghost), shipInk = inkCoverage(ship)
            print("  the ghost lays down \(ghostInk) of ink, a working ship \(shipInk)")
            check(ghostInk > 0 && ghostInk * 3 < shipInk,
                  "and faded: a dashed outline, \(ghostInk) of the ink a working ship has (\(shipInk))", &ok)
        } else {
            fail("the paused or the working ship has no picture to measure", &ok)
        }
    }

    // MARK: 4 - the lights

    private static func checkTheLights(_ ok: inout Bool) {
        print("\n-- the lights: none, some, six, past six, and not known --")
        let counts: [(Int, Int)] = [(0, 0), (1, 1), (6, 6), (7, 6), (12, 6), (-1, 0)]
        for (count, lit) in counts {
            let lights = VegapunkSea.Lights.count(count)
            check(lights.lit == lit, "\(count) waiting lights \(lights.lit)", &ok)
        }
        check(VegapunkSea.Lights.notKnown.lit == 0, "a count that is not known lights none", &ok)
        let lead = "Egghead dome island. The first mate is idle. "
        let labels: [(VegapunkSea.Lights, String)] = [
            (.count(0), lead + "No lights are lit. Nothing waits on you."),
            (.count(1), lead + "1 of 6 lights is lit, one for each call waiting on you."),
            (.count(6), lead + "6 of 6 lights are lit, one for each call waiting on you."),
            (.count(8), lead + "All 6 lights are lit. 8 calls wait on you, more than the lights show."),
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
        for (count, lit) in [(2, 2), (8, 6), (9, 6)] {
            island.render(firstMate: .idle, lights: .count(count), greyed: false, palette: palette, themeID: "dusk")
            let drawnLit = island.lights.filter { same($0.fillColor, VegapunkScenePalette.lampCall) }.count
            let hollow = island.lights.filter { $0.fillColor == nil && $0.lineDashPattern == nil }.count
            check(drawnLit == lit && hollow == 6 - lit, "\(count) waiting draws \(drawnLit) lit and \(hollow) hollow", &ok)
            let words = writing(under: island.container)
            check(words.isEmpty, "\(count) waiting: the island writes no number (the captain took the badge off), "
                    + "and writes \(words)", &ok)
        }
        island.render(firstMate: .idle, lights: .notKnown, greyed: true, palette: palette, themeID: "dusk")
        check(island.lights.allSatisfy { $0.fillColor == nil && $0.lineDashPattern != nil }
                && writing(under: island.container).isEmpty,
              "a failed read dashes all six lights, never six dark lights, and writes nothing", &ok)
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
        check(sea.readFailed && sea.ships.count == 3 && sea.ships.allSatisfy { $0.look == .unknown && !$0.isSailing },
              "every ship is the outline, and none sails", &ok)
        check(sea.lights == .notKnown && sea.failedNote == "Read failed at 10:16 \u{00B7} states not known"
                && sea.notes == [sea.failedNote].compactMap { $0 },
              "the lights are not known and the corner says when the read failed: "
                + "\(String(describing: sea.failedNote))", &ok)
        check(sea.ships.allSatisfy { $0.card.state == "Not known" && $0.card.progress == nil
                && $0.card.now == "The last fleet read failed at 10:16, so this ship\u{2019}s state is not known."
                && $0.label.hasSuffix(" ?") },
              "every card says the read failed and claims no route", &ok)
        check(sea.summary == "3 ships at sea. The last fleet read failed, so their states are not known.",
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
        check(calm.ships.isEmpty && calm.lights == .count(0) && calm.summary == "No ship is at sea. No crewmate is live.",
              "a read, empty fleet is a calm sea with its lights out, and says so", &ok)
    }

    // MARK: 6 - bounds

    private static func checkTheBounds(_ ok: inout Bool) {
        print("\n-- bounded: 24 ships at most, and the picture cache (GL-35) --")
        let ids = (0..<30).map { "t\($0)" }
        guard let snapshot = snapshot(ids.map { record($0) }, ids.map { task($0, nil) }),
              let sea = VegapunkSceneModel.sea(from: .read(snapshot, at: readAt), clock: clock) else {
            fail("the thirty-crewmate fixture gave no sea", &ok)
            return
        }
        check(sea.ships.count == VegapunkSceneModel.maximumShips && sea.hiddenShips == 6
                && sea.hiddenWords == "+6 more crewmates" && sea.notes == ["+6 more crewmates"],
              "thirty crewmates draw \(sea.ships.count) ships and count \(sea.hiddenShips) more", &ok)
        check(sea.summary == "30 ships at sea: 24 not known, 6 not drawn.", "the summary: \(sea.summary)", &ok)
        let view = scene(sea)
        check(view.nodes.count == 24 && view.debugNoteText == "+6 more crewmates",
              "drawn: 24 ships and the note", &ok)

        guard let full = fullSea(&ok), let one = workingSea(1) else { return }
        view.render(full, theme: .dusk)
        settle(view)
        check(view.debugPictureCount == 3, "three looks, three pictures: \(view.debugPictureCount)", &ok)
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

    /// FA-UI-07 of the 2026-12-23 review: a ship berthed at the top of the
    /// inner lane rested behind the dome, its hull and its name under it.
    private static func checkNoShipRestsBehindTheDome(_ ok: inout Bool) {
        print("\n-- FA-UI-07: no ship rests behind the dome --")
        let saved = HelmMotion.reducedOverrideForTests
        HelmMotion.reducedOverrideForTests = true
        defer { HelmMotion.reducedOverrideForTests = saved }
        // A done ship berthed at the top of the inner ring, behind the dome,
        // a working ship held at the top of the working lane, under the
        // antenna, and four more at berths clear of both.
        guard let six = workingSea(6) else {
            fail("the six-ship fixture gave no sea", &ok)
            return
        }
        let sea = moored(six, [(.done, 0, 268), (.done, 0, 152), (.needsYou, 0, 90), (.blocked, 2, 200),
                               (.paused, 2, 334), (.working, 1, 268)])
        for size in [NSSize(width: 760, height: 440), NSSize(width: 1247, height: 854)] {
            let view = scene(sea, size: size)
            let dome = view.island.domeFrame
            let berthed = view.nodes.filter { abs($0.ship.startAngle - 268) < 1 }
            check(!dome.isNull && berthed.count == 2 && view.nodes.allSatisfy { !$0.isSailing },
                  "fixture: at \(size) two still ships rest at the top of the inner ring and the working lane (268), "
                    + "behind the dome and its antenna: \(view.nodes.map { ($0.laneIndex, $0.ship.startAngle) })", &ok)
            check(berthed.allSatisfy { $0.angle != $0.ship.startAngle },
                  "FA-UI-07: at \(size) each ship berthed behind the dome or its antenna moved along its lane: "
                    + "\(berthed.map(\.angle))", &ok)
            let others = view.nodes.filter { node in !berthed.contains { $0 === node } }
            check(others.allSatisfy { $0.angle == $0.ship.startAngle },
                  "and every other ship keeps its berth: \(others.map { ($0.ship.startAngle, $0.angle) })", &ok)
            for node in view.nodes {
                let behind = node.container.zPosition == VegapunkShipNode.backDepth
                check(!(behind && node.reachFrame.intersects(dome)),
                      "FA-UI-07: at \(size) \(node.id) rests behind the dome: \(node.reachFrame) and \(dome)", &ok)
            }
        }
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
        let room = VegapunkSceneView.room(size: view.bounds.size, clearance: view.clearance)
        let wider = VegapunkSceneView.centre(geometry.orbitWidth + 1, in: room, avoiding: view.clearance.corner,
                                             tagHeight: VegapunkShipNode.tallestTagHeight)
        check(geometry.orbitWidth > 0 && (geometry.orbitWidth >= VegapunkSceneView.maximumOrbit || wider == nil)
                && abs(view.island.drawnFrame.midX - room.midX) <= 1,
              "a sea's orbit is as wide as the room above the band holds, and centred: "
                + "\(geometry.orbitWidth), island at \(view.island.drawnFrame.midX) in \(room)", &ok)
        check(view.island.container.zPosition == VegapunkIslandNode.depth, "the island sits at its depth", &ok)
        for node in view.nodes {
            let near = sin(node.angle * .pi / 180) > 0
            let lane = geometry.lane(node.laneIndex)
            let onLane = VegapunkShipNode.point(node.angle, on: lane)
            check(node.container.zPosition == (near ? VegapunkShipNode.frontDepth : VegapunkShipNode.backDepth)
                    && hypot(node.container.position.x - onLane.x, node.container.position.y - onLane.y) < 0.01,
                  "\(node.id) at \(node.angle) degrees is on its lane and \(near ? "in front of" : "behind") the island",
                  &ok)
        }
        check(view.nodes.allSatisfy { $0.tagMode == .full && !$0.tag.isHidden },
              "a roomy sea of four writes every name", &ok)
        check(view.nodes.allSatisfy { $0.picture.contents != nil } && node(view, scout)?.wake.isHidden == true
                && node(view, phase0)?.wake.isHidden == false && node(view, lockFix)?.ring.isHidden == false
                && node(view, phase0)?.ring.isHidden == true
                && node(view, scout)?.markDisc.isHidden == false && node(view, phase0)?.markDisc.isHidden == true,
              "a wake for working, a ring for a call, and a mark for done", &ok)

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
        check(elements.last?.accessibilityPerformPress() == true && view.pinnedID == lockFix
                && view.card.debugTaskID == "grandline-lock-fix",
              "VoiceOver's press on a ship pins its card", &ok)
        check(view.accessibilityChildren()?.contains { ($0 as AnyObject) === view.card } == true,
              "and the open card is read after the ships", &ok)
        view.pin(nil)
        check(view.card.isHidden && view.accessibilityChildren()?.contains { ($0 as AnyObject) === view.card } == false,
              "a card let go is gone, and out of what VoiceOver reads", &ok)
    }

    // MARK: 8b - rings and berths

    private static func checkTheBerths(_ ok: inout Bool) {
        print("\n-- option A: a ship's ring and berth say its state --")
        typealias Berth = VegapunkSceneModel.Berth
        typealias Ring = VegapunkSceneModel.Ring
        let rings: [(VegapunkShip.Look, Ring)] = [(.needsYou, .call), (.done, .call), (.working, .working),
                                                  (.blocked, .anchorage), (.failed, .anchorage),
                                                  (.paused, .anchorage), (.unknown, .anchorage)]
        for (look, ring) in rings {
            check(VegapunkSceneModel.ring(for: look) == ring, "\(look) lies on the \(ring) ring", &ok)
        }
        check(VegapunkSceneModel.berths(for: []).isEmpty, "no ships, no berths", &ok)

        // Every look at once, in the sea's order: the lane's two ships across
        // the island from each other, the calls at the front of the inner
        // ring, done at its home berth, and the rest at anchor.
        let looks: [VegapunkShip.Look] = [.working, .needsYou, .done, .blocked, .paused, .unknown, .failed,
                                          .needsYou, .working]
        var expected: [Berth] = [Berth(lane: 1, angle: 28), Berth(lane: 0, angle: 90), Berth(lane: 0, angle: 152)]
        expected.append(contentsOf: [Berth(lane: 2, angle: 200), Berth(lane: 2, angle: 334), Berth(lane: 2, angle: 270)])
        expected.append(contentsOf: [Berth(lane: 2, angle: 228), Berth(lane: 0, angle: 56), Berth(lane: 1, angle: 208)])
        let mixed = VegapunkSceneModel.berths(for: looks)
        check(mixed == expected, "every look takes its own berth: "
                + "\(mixed.map { "\($0.lane)@\(Int($0.angle))" })", &ok)

        var spread = true, apart = true
        for count in 1...VegapunkSceneModel.maximumShips {
            let berths = VegapunkSceneModel.berths(for: Array(repeating: .working, count: count))
            let angles = berths.map(\.angle).sorted()
            if !berths.allSatisfy({ $0.lane == Ring.working.rawValue }) || berths.first?.angle != 28 { spread = false }
            let step: Double = 360 / Double(count)
            for (a, b) in zip(angles, angles.dropFirst()) where abs(b - a - step) > 1e-6 { spread = false }
            for (i, a) in berths.enumerated() {
                for b in berths[(i + 1)...] where VegapunkSceneModel.separation(a.angle, b.angle) < 1e-6 { apart = false }
            }
        }
        check(spread, "from 1 to 24 working ships sail the working lane an even step apart, the first at 28", &ok)
        check(apart, "no two working ships set off at one angle", &ok)
        let calls = VegapunkSceneModel.berths(for: Array(repeating: .needsYou, count: 4))
        check(calls.map(\.angle) == [90, 56, 124, 22] && calls.allSatisfy { $0.lane == 0 },
              "four calls fill the front of the inner ring from its middle out: \(calls.map(\.angle))", &ok)

        // Joining a sea whose ships are where they are.
        let joins: [(VegapunkShip.Look, [Berth], Berth, String)] = [
            (.working, [], Berth(lane: 1, angle: 28), "an empty lane's first ship sets off at 28"),
            (.working, [Berth(lane: 1, angle: 28)], Berth(lane: 1, angle: 208), "a second across the island"),
            (.working, [Berth(lane: 1, angle: 28), Berth(lane: 0, angle: 208)], Berth(lane: 1, angle: 208),
             "another ring's ships leave the lane's gap alone"),
            (.needsYou, [Berth(lane: 0, angle: 90)], Berth(lane: 0, angle: 56), "a second call beside the first"),
            (.needsYou, [Berth(lane: 0, angle: 90), Berth(lane: 0, angle: 56), Berth(lane: 0, angle: 124),
                         Berth(lane: 0, angle: 22)], Berth(lane: 0, angle: 253),
             "a fifth call takes the inner ring's widest gap"),
            (.done, [Berth(lane: 0, angle: 160)], Berth(lane: 0, angle: 208),
             "a done ship skips the home berths too close to a ship there"),
            (.blocked, [Berth(lane: 2, angle: 200), Berth(lane: 1, angle: 228)], Berth(lane: 2, angle: 228),
             "a second blocked ship along the anchorage"),
            (.paused, [], Berth(lane: 2, angle: 334), "a paused ship off the anchorage's right"),
            (.unknown, [], Berth(lane: 2, angle: 270), "a ship not known at the anchorage's back"),
        ]
        for (look, ships, want, words) in joins {
            let berth = VegapunkSceneModel.berth(for: look, among: ships)
            check(berth == want, "\(words): \(look) joining \(ships.map { "\($0.lane)@\(Int($0.angle))" }) took "
                    + "\(berth.lane)@\(berth.angle)", &ok)
        }
        check(VegapunkSceneModel.mooring(for: .blocked) == VegapunkSceneModel.mooring(for: .failed)
                && VegapunkSceneModel.mooring(for: .blocked) != VegapunkSceneModel.mooring(for: .paused),
              "blocked and failed share a mooring, so a blocked ship that fails stays where it is", &ok)

        // The captain's two ships: one at sea, then a second ahead of it in
        // the backlog. The model deals the lane again; the sea moves no ship.
        guard let seaOne = crewSea([("a", "working")]), let seaTwo = crewSea([("b", "working"), ("a", "working")]),
              let seaThree = crewSea([("b", "working"), ("a", "working"), ("c", "working")]) else {
            fail("the berth fixtures gave no sea", &ok)
            return
        }
        let view = scene(seaOne)
        let a = node(view, "flight:a")
        let aLane: Int = a?.laneIndex ?? -1, aAngle: Double = a?.angle ?? -1
        check(aLane == 1 && aAngle == 28, "one ship sets off on the working lane at 28 degrees", &ok)
        check(seaTwo.ships.map(\.startAngle) == [28, 208] && seaTwo.ships.last?.id == "flight:a",
              "a second crewmate ahead in the backlog deals the model's berths again: "
                + "\(seaTwo.ships.map(\.startAngle))", &ok)
        view.render(seaTwo, theme: .dusk)
        settle(view)
        let kept = node(view, "flight:a"), joined = node(view, "flight:b")
        let keptLane: Int = kept?.laneIndex ?? -1, keptAngle: Double = kept?.angle ?? -1
        check(kept === a && keptLane == 1 && keptAngle == 28,
              "the ship at sea keeps its place: lane \(keptLane) at \(keptAngle)", &ok)
        if let kept, let joined, let geometry = view.geometry {
            check(joined.laneIndex == 1 && VegapunkSceneModel.separation(joined.angle, kept.angle) == 180,
                  "the ship that joins takes the lane's widest gap, across the island: lane \(joined.laneIndex) "
                    + "at \(joined.angle)", &ok)
            for each in [kept, joined] {
                let onLane = VegapunkShipNode.point(each.angle, on: geometry.lane(each.laneIndex))
                check(hypot(each.container.position.x - onLane.x, each.container.position.y - onLane.y) < 0.01,
                      "\(each.id) is drawn on its own lane", &ok)
            }
        } else {
            fail("the second ship was not drawn", &ok)
        }
        view.render(seaThree, theme: .dusk)
        settle(view)
        let firstAngle: Double = node(view, "flight:a")?.angle ?? -1
        let secondAngle: Double = node(view, "flight:b")?.angle ?? -1
        let thirdAngle: Double = node(view, "flight:c")?.angle ?? -1
        check(firstAngle == 28 && secondAngle == 208 && thirdAngle == 118,
              "a third takes the lane's first widest gap, and the two at sea stay put: "
                + "\(view.nodes.map { "\($0.id)=\($0.laneIndex)@\($0.angle)" })", &ok)
    }

    /// The transit's own poses (option A's mock), worked out with no view.
    private static func checkTheTransits(_ ok: inout Bool) {
        print("\n-- option A: one transit between places, a spiral in and a spiral out --")
        typealias Polar = VegapunkShipNode.Polar
        typealias Transit = VegapunkShipNode.Transit
        let near: (Polar, Polar) -> Bool = { a, b in
            VegapunkSceneModel.separation(a.angle, b.angle) < 1e-6 && abs(a.radii.width - b.radii.width) < 1e-6
                && abs(a.radii.height - b.radii.height) < 1e-6 && abs(a.alpha - b.alpha) < 1e-6
        }
        let working = CGSize(width: 260, height: 120), inner = CGSize(width: 180, height: 84)
        let duration = HelmMotion.Loop.transit
        let still = Transit(kind: .move, start: 10, duration: duration, from: Polar(radii: working, angle: 350),
                            to: Polar(radii: inner, angle: 10))
        check(near(still.pose(at: 0), still.from) && near(still.pose(at: duration), still.to),
              "a move starts where the ship was drawn and ends at its berth", &ok)
        let middle = still.pose(at: duration / 2)
        check(VegapunkSceneModel.separation(middle.angle, 0) < 1e-6 && abs(middle.radii.width - 220) < 1e-6,
              "half way it is half way, round the short way: \(middle.angle) at \(middle.radii.width)", &ok)
        let early = still.pose(at: duration * 0.1), late = still.pose(at: duration * 0.9)
        check(VegapunkSceneModel.separation(early.angle, 350) < 2 && VegapunkSceneModel.separation(late.angle, 10) < 2,
              "and it eases in and out: \(early.angle) and \(late.angle)", &ok)

        // A ship bound for the lane meets its berth where it has sailed to.
        let speed: Double = 360 / HelmMotion.Loop.workingLane
        let toLane = Transit(kind: .move, start: 0, duration: duration, from: Polar(radii: inner, angle: 90),
                             to: Polar(radii: working, angle: 28, speed: speed))
        check(VegapunkSceneModel.separation(toLane.pose(at: duration).angle, 28 + speed * duration) < 1e-6,
              "a ship bound for the lane arrives where its berth has sailed to: \(toLane.pose(at: duration).angle)",
              &ok)

        let arrive = Transit(kind: .arrive, start: 0, duration: HelmMotion.Loop.arrival,
                             from: Polar(radii: CGSize(width: 676, height: 312), angle: VegapunkShipNode.entryAngle,
                                         alpha: 0),
                             to: Polar(radii: working, angle: 28))
        let fadeEnd = HelmMotion.Loop.arrival * VegapunkShipNode.arrivalFade
        check(arrive.pose(at: 0).alpha == 0 && abs(arrive.pose(at: fadeEnd / 2).alpha - 0.5) < 1e-6
                && arrive.pose(at: fadeEnd).alpha == 1 && arrive.pose(at: HelmMotion.Loop.arrival / 2).alpha == 1
                && near(arrive.pose(at: HelmMotion.Loop.arrival), arrive.to),
              "an arrival sets out unseen from the edge of the sea, is whole once it has faded in, and ends at its "
                + "berth: \(arrive.pose(at: HelmMotion.Loop.arrival / 2).alpha) half way", &ok)

        let leave = Transit(kind: .leave, start: 0, duration: HelmMotion.Loop.departure,
                            from: Polar(radii: inner, angle: 152), to: Polar(radii: inner, angle: 152))
        let gone = leave.pose(at: HelmMotion.Loop.departure)
        let spread = 1 + VegapunkShipNode.leaveSpread
        check(gone.alpha == 0 && abs(gone.radii.width - inner.width * spread) < 1e-6
                && VegapunkSceneModel.separation(gone.angle, 152 + VegapunkShipNode.leaveTurn) < 1e-6,
              "a leave spirals out and fades to nothing: \(gone.angle) at \(gone.radii.width), alpha \(gone.alpha)",
              &ok)
        check(leave.pose(at: HelmMotion.Loop.departure * VegapunkShipNode.leaveFade.from).alpha == 1,
              "and it fades only over its last three sevenths", &ok)

        // The picture eases from the heading it showed to the way it moves,
        // and into the heading its berth shows.
        let poses = (0...VegapunkShipNode.transitSamples).map { still.pose(at: duration * Double($0) / 60) }
        let points = poses.map { VegapunkShipNode.point($0.angle, centre: .zero, radii: $0.radii) }
        let headings = VegapunkShipNode.headings(along: points, poses: poses, from: 200, to: 130)
        check(headings.count == poses.count && headings.first == 200
                && VegapunkSceneModel.separation(headings.last ?? 0, 130) < 1e-6,
              "a transit's pictures start at the heading shown and end at the berth's: "
                + "\(headings.first ?? -1) to \(headings.last ?? -1)", &ok)
    }

    /// A change of state, a join and a re-read, in the sea.
    private static func checkMovesInTheSea(_ ok: inout Bool) {
        print("\n-- option A: a change of state sails to its new berth; Reduce Motion jumps --")
        guard let before = crewSea([("a", "working"), ("b", "working")]),
              let asked = crewSea([("a", "working"), ("b", "working")], asking: ["a"]),
              let blocked = crewSea([("a", "blocked"), ("b", "working")]),
              let back = crewSea([("a", "working"), ("b", "working")]),
              let joined = crewSea([("a", "working"), ("b", "working"), ("c", "done")]) else {
            fail("the move fixtures gave no sea", &ok)
            return
        }
        // The first sea lands in a sea already laid out and moving, where a
        // ship that joins would sail in.
        let view = VegapunkSceneView(frame: NSRect(x: 0, y: 0, width: 760, height: 440))
        settle(view)
        view.setActive(true)
        check(view.geometry != nil && view.orbitAllowed, "fixture: the first sea meets a sea that may move", &ok)
        view.render(before, theme: .dusk)
        settle(view)
        check(view.nodes.count == 2 && view.nodes.allSatisfy { $0.transit == nil },
              "the first sea is placed as it is: nothing sails in", &ok)
        let b = node(view, "flight:b")
        let bAngle = b?.angle(at: CACurrentMediaTime()) ?? -1

        // Asked a question: to the front of the inner ring, in one transit.
        let drawn = node(view, "flight:a")?.polar(at: CACurrentMediaTime())
        view.render(asked, theme: .dusk)
        guard let a = node(view, "flight:a"), let move = a.transit, let geometry = view.geometry else {
            fail("a ship that was asked a question did not move", &ok)
            return
        }
        check(move.kind == .move && move.duration == HelmMotion.Loop.transit && a.laneIndex == 0 && a.angle == 90,
              "a call sails to the front of the inner ring: \(move.kind) to \(a.laneIndex)@\(a.angle)", &ok)
        if let drawn {
            check(VegapunkSceneModel.separation(move.from.angle, drawn.angle) < 1,
                  "from where it was drawn: \(move.from.angle), drawn at \(drawn.angle)", &ok)
        }
        let keys = Set(a.container.animationKeys() ?? [])
        let at = VegapunkShipNode.point(a.angle, on: geometry.lane(0))
        check(keys.isSuperset(of: [VegapunkShipNode.Key.movePlace, VegapunkShipNode.Key.moveFade])
                && !keys.contains(VegapunkShipNode.Key.place) && !a.isSailing
                && hypot(a.container.position.x - at.x, a.container.position.y - at.y) < 0.01,
              "its move runs, it sails no more, and under the move it is already at its berth: \(keys.sorted())", &ok)
        let movePlace = a.container.animation(forKey: VegapunkShipNode.Key.movePlace) as? CAKeyframeAnimation
        check(movePlace?.values?.count == VegapunkShipNode.transitSamples + 1
                && (movePlace?.preferredFrameRateRange.maximum ?? 99) <= 30
                && movePlace?.repeatCount == 0,
              "the move is one pass of sampled keyframes at no more than 30 frames a second", &ok)
        check(VegapunkShipNode.Key.transit.allSatisfy { VegapunkShipNode.Key.orbit.contains($0) },
              "the move's keys are the orbit's, so Low Power Mode lets a ship move", &ok)
        let bAfter = node(view, "flight:b")?.angle(at: CACurrentMediaTime()) ?? -1
        check(node(view, "flight:b") === b && node(view, "flight:b")?.transit == nil
                && VegapunkSceneModel.separation(bAfter, bAngle) < 5,
              "the ship whose state did not change sails on from where it was: \(bAngle) to \(bAfter)", &ok)
        check(view.surface.callWaiting && view.surface.callRing.opacity > 0,
              "and the inner ring's dots light while the call waits", &ok)

        // Answered and blocked: along to the anchorage.
        view.render(blocked, theme: .dusk)
        check(a.laneIndex == 2 && a.angle == 200 && a.transit?.kind == .move && a.mooring == .anchor,
              "a blocked ship moves out to the anchorage: \(a.laneIndex)@\(a.angle)", &ok)
        check(!view.surface.callWaiting && view.surface.callRing.opacity == 0,
              "and with no call waiting the inner ring is dark", &ok)

        // Working again: bound for the lane, its turn queued for the move's end.
        view.render(back, theme: .dusk)
        if let transit = a.transit {
            let sailedFrom = a.isSailing ? a.angle(at: transit.end) : -1
            check(a.laneIndex == 1 && transit.to.speed > 0 && a.isSailing
                    && a.container.animation(forKey: VegapunkShipNode.Key.place)?.beginTime == transit.end
                    && VegapunkSceneModel.separation(sailedFrom, transit.pose(at: transit.duration).angle) < 1e-6,
                  "a ship bound for the lane starts its turn where the move ends, when it ends", &ok)
        } else {
            fail("a ship set working again did not move", &ok)
        }

        // A ship that joins sails in.
        view.render(joined, theme: .dusk)
        let c = node(view, "flight:c")
        check(c?.transit?.kind == .arrive && c?.transit?.duration == HelmMotion.Loop.arrival
                && c?.transit?.from.alpha == 0 && c?.laneIndex == 0 && c?.angle == 152,
              "a ship that joins sails in from the edge of the sea to its home berth", &ok)

        // A failed read moves no ship.
        guard let snapshot = VegapunkSnapshotSelfTest.decode("""
                  {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z",
                   "backlog": {"records": [\(record("a")), \(record("b")), \(record("c"))]},
                   "tasks": [\(task("a", "working")), \(task("b", "working")), \(task("c", "done"))]}
                  """),
              let failed = VegapunkSceneModel.sea(from: .failed(.notJSON, at: failedAt, last: snapshot,
                                                                lastReadAt: readAt), clock: clock) else {
            fail("the failed read gave no sea", &ok)
            return
        }
        let places = view.nodes.map { "\($0.laneIndex)@\(Int($0.angle))" }
        view.render(failed, theme: .dusk)
        check(view.nodes.map { "\($0.laneIndex)@\(Int($0.angle))" } == places,
              "a failed read says nothing new about where a ship belongs, so none moves: \(places)", &ok)

        // Under Reduce Motion a change of state is a jump.
        HelmMotion.reducedOverrideForTests = true
        view.setActive(true)
        check(view.nodes.allSatisfy { $0.transit == nil && $0.container.animationKeys() == nil },
              "Reduce Motion ends every move at once, at its berth", &ok)
        view.render(asked, theme: .dusk)
        let jumped = node(view, "flight:a")
        let jumpAt = jumped.map { VegapunkShipNode.point($0.angle, on: geometry.lane($0.laneIndex)) } ?? .zero
        check(jumped?.transit == nil && jumped?.laneIndex == 0 && jumped?.container.animationKeys() == nil
                && hypot((jumped?.container.position.x ?? 0) - jumpAt.x, (jumped?.container.position.y ?? 0) - jumpAt.y) < 0.01,
              "and a call under Reduce Motion is at the front of the inner ring at once", &ok)
        HelmMotion.reducedOverrideForTests = false
    }

    /// A gone ship spirals out and stays on the stage until its leave ends.
    private static func checkLeavingShips(_ ok: inout Bool) {
        print("\n-- option A: a gone ship spirals out, then leaves the stage --")
        guard let both = crewSea([("a", "done"), ("b", "working")]), let one = crewSea([("b", "working")]) else {
            fail("the leaving fixtures gave no sea", &ok)
            return
        }
        let view = scene(both)
        view.setActive(true)
        guard let a = node(view, "flight:a") else {
            fail("the leaving ship was never drawn", &ok)
            return
        }
        let frame = a.container.frame
        view.render(one, theme: .dusk)
        check(node(view, "flight:a") == nil && view.leaving.count == 1 && view.leaving.first === a
                && a.container.superlayer === view.stage,
              "a gone ship is no ship of the sea's, and still on the stage", &ok)
        check(a.transit?.kind == .leave && a.transit?.duration == HelmMotion.Loop.departure
                && a.container.opacity == 0 && a.container.animation(forKey: VegapunkShipNode.Key.moveFade) != nil,
              "it spirals out and fades, and under its leave it is already gone", &ok)
        check(view.debugLeaveTimerIsSet, "the sea waits for its leave to end", &ok)
        check(!view.debugElements.contains { $0.target == "flight:a" }
                && view.shipID(at: NSPoint(x: frame.midX, y: frame.midY)) != "flight:a",
              "a leaving ship is no VoiceOver element and takes no pointer", &ok)

        view.debugFireLeaveTimer()
        check(a.container.superlayer == nil && view.leaving.isEmpty && !view.debugLeaveTimerIsSet,
              "its leave's end takes it off the stage", &ok)

        // A ship that comes back while it leaves turns round.
        view.render(both, theme: .dusk)
        guard let back = node(view, "flight:a") else {
            fail("the returning ship was not drawn", &ok)
            return
        }
        view.render(one, theme: .dusk)
        view.render(both, theme: .dusk)
        check(node(view, "flight:a") === back && view.leaving.isEmpty && back.transit?.kind == .move
                && back.container.opacity == 1 && back.container.superlayer === view.stage,
              "a ship that comes back while it leaves is the same ship, sailing back", &ok)

        // Held still, a gone ship goes at once.
        HelmMotion.reducedOverrideForTests = true
        view.setActive(true)
        view.render(one, theme: .dusk)
        check(back.container.superlayer == nil && view.leaving.isEmpty && !view.debugLeaveTimerIsSet,
              "under Reduce Motion a gone ship leaves the stage at once", &ok)
        HelmMotion.reducedOverrideForTests = false
        view.setActive(true)
        view.render(both, theme: .dusk)
        if let again = node(view, "flight:a") {
            view.render(one, theme: .dusk)
            check(view.leaving.first === again, "fixture: a ship leaving again", &ok)
            view.setActive(false)
            check(again.container.superlayer == nil && view.leaving.isEmpty,
                  "and a sea taken off screen mid-leave takes the ship off at once", &ok)
        }
    }

    /// The water and the lamps' reflections (option A's water, option D's light).
    private static func checkTheWater(_ ok: inout Bool) {
        print("\n-- the water: shallows, glow, the call ring, its loops and the reflections --")
        let palette = VegapunkScenePalette.forTheme(.dusk)
        let size = CGSize(width: 260, height: 222)
        let withShallows = VegapunkSceneArt.islandImage(size: size, scale: 2, palette: palette, greyed: false)
        let without = VegapunkSceneArt.islandImage(size: size, scale: 2, palette: palette, greyed: false,
                                                   shallows: false)
        if let withShallows, let without {
            check(differ(withShallows, without), "fixture: the island drawn without its shallows differs", &ok)
        } else {
            fail("the island could not be drawn", &ok)
        }
        check(VegapunkIslandNode().drawsShallows, "the chart's island keeps its shallows", &ok)

        let levels: [(Int?, Float)] = [(nil, 0), (0, 0), (1, 0.4), (3, 0.7), (5, 1), (9, 1)]
        for (lit, level) in levels {
            let glow = VegapunkSceneWater.glowLevel(lit: lit)
            check(abs(glow - level) < 1e-5, "the glow for \(String(describing: lit)) lights is \(glow), want \(level)", &ok)
        }

        guard let sea = fullSea(&ok), let calm = workingSea(3) else { return }
        // A sea laid out before it has any room: the probe that rendered
        // this page first trapped here, a swell row's repeat being zero.
        let empty = scene(sea, size: .zero)
        empty.setActive(true)
        empty.setFrameSize(NSSize(width: 1, height: 0))
        settle(empty)
        check(empty.surface.unit == 0 && empty.surface.rows.allSatisfy { $0.path == nil },
              "a sea with no room lays out no water, and does not fault", &ok)
        let view = scene(sea)
        check(!view.island.drawsShallows, "the sea's island leaves its shallows to the water, which breathes", &ok)
        check(view.surface.callRing.opacity == VegapunkSceneArt.Water.callRingOpacity
                && abs(view.surface.glow.opacity - VegapunkSceneWater.glowLevel(lit: 3)) < 1e-5,
              "three calls light the inner ring and warm the glow: \(view.surface.glow.opacity)", &ok)
        let quiet = scene(calm)
        check(quiet.surface.callRing.opacity == 0 && quiet.surface.glow.opacity == 0,
              "with no call waiting the inner ring and the glow are dark", &ok)

        view.setActive(true)
        let water = view.surface
        typealias Key = VegapunkSceneWater.Key
        let loops: [(String, CALayer, String, CFTimeInterval)] = [
            ("the light pool", water.pool, Key.pool, HelmMotion.Loop.lightPool),
            ("the front swell row", water.rows[3], Key.swell, HelmMotion.Loop.swellRows[3]),
            ("the current's flecks", water.flecks, Key.current, HelmMotion.Loop.current),
            ("the inner ring's dots", water.callRing, Key.callRing, HelmMotion.Loop.callRing),
            ("the shallows", water.shallows, Key.shallows, HelmMotion.Loop.shallows),
            ("the shore's foam", water.shoreFoam, Key.shoreFoam, HelmMotion.Loop.shoreFoam),
            ("a ripple", water.ripples[1], Key.ripple, HelmMotion.Loop.ripple),
        ]
        for (name, layer, key, period) in loops {
            let animation = layer.animation(forKey: key)
            check(animation?.duration == period && (animation?.preferredFrameRateRange.maximum ?? 99) <= 30,
                  "on screen \(name) runs on its HelmMotion.Loop period: \(String(describing: animation?.duration))",
                  &ok)
        }
        check(water.rows.allSatisfy { $0.animation(forKey: Key.swell) != nil },
              "every swell row drifts", &ok)
        if let flow = water.flecks.animation(forKey: Key.current) as? CABasicAnimation,
           let travel = (flow.fromValue as? NSNumber)?.doubleValue, let geometry = view.geometry {
            let lane = geometry.lanes[VegapunkSceneModel.Ring.working.rawValue]
            let length = VegapunkSceneWater.ring(centre: geometry.centre, radii: lane).length
            let fleck: Double = travel / HelmMotion.Loop.current
            let ship: Double = Double(length) / HelmMotion.Loop.workingLane
            check(abs(fleck - ship) < 0.01 * ship, "the flecks flow as fast as a ship sails: \(fleck) and \(ship)", &ok)
        } else {
            fail("the current's flow could not be read", &ok)
        }
        quiet.setActive(true)
        check(quiet.surface.callRing.animation(forKey: Key.callRing) == nil
                && quiet.surface.pool.animation(forKey: Key.pool) != nil,
              "with no call waiting the inner ring's dots stand still", &ok)

        HelmMotion.reducedOverrideForTests = true
        view.setActive(true)
        check(water.layers.allSatisfy { $0.animationKeys() == nil } && water.ripples.allSatisfy { $0.opacity == 0 }
                && water.callRing.opacity == VegapunkSceneArt.Water.callRingOpacity
                && water.glow.opacity > 0,
              "under Reduce Motion the water holds still, no ripple shows, and the light still says a call waits",
              &ok)
        HelmMotion.reducedOverrideForTests = false
        view.setActive(true)

        print("\n-- option D: each lamp's reflection in the water --")
        let looks: [VegapunkShip.Look] = [.working, .needsYou, .done, .blocked, .paused, .unknown]
        guard let six = workingSea(6) else { return }
        let lamps = scene(moored(six, [(.working, 1, 28), (.needsYou, 0, 90), (.done, 0, 152), (.blocked, 2, 200),
                                       (.paused, 2, 334), (.unknown, 2, 270)]))
        for (index, look) in looks.enumerated() {
            guard let ship = lamps.nodes.first(where: { $0.ship.id == six.ships[index].id }) else { continue }
            let shows = look != .paused && look != .unknown
            let colour = ship.reflectionBars.first?.backgroundColor
            check(ship.reflection.isHidden == !shows
                    && (!shows || colour.map { NSColor(cgColor: $0) } == VegapunkScenePalette.lamp(for: look)),
                  "a \(look) ship \(shows ? "throws its lamp's light into the water" : "has no lamp to reflect")", &ok)
        }
        lamps.setActive(true)
        let working = lamps.nodes.first { $0.ship.look == .working }
        let bars = working?.reflectionBars ?? []
        let shimmers = bars.compactMap { $0.animation(forKey: VegapunkShipNode.Key.shimmer) }
        check(bars.count == VegapunkSceneArt.Reflection.bars && shimmers.count == bars.count
                && shimmers.allSatisfy { $0.duration == HelmMotion.Loop.shimmer }
                && Set(shimmers.map(\.beginTime)).count == bars.count,
              "on screen each bar shimmers on the Loop period, a little after the one above", &ok)
        let widths = bars.map(\.bounds.width)
        check(zip(widths, widths.dropFirst()).allSatisfy { $0 > $1 } && bars.allSatisfy { $0.position.y < 0 },
              "the bars narrow as they fall away below the waterline: \(widths)", &ok)
        lamps.motionPaused = true
        check(bars.allSatisfy { $0.animationKeys() == nil }, "Pause motion holds the shimmer still", &ok)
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
        // A ship's name is wider than its hull. The render that found this
        // had the card beside the hull, over the end of the name.
        let room = CGRect(x: 10, y: 100, width: 740, height: 330)
        let hull = CGRect(x: 300, y: 300, width: 50, height: 44)
        let reach = hull.union(CGRect(x: 260, y: 290, width: 130, height: 18))
        let byHull = VegapunkSceneView.cardFrame(size: size, beside: hull, in: room, avoiding: .zero)
        check(byHull.intersects(reach), "fixture: a card beside the hull alone covers its ship's name: \(byHull)", &ok)
        let whole = VegapunkSceneView.cardFrame(size: size, beside: reach, hull: hull, in: room, avoiding: .zero)
        check(room.contains(whole) && !whole.intersects(reach),
              "a card goes beside the whole ship, its name too, where the sea has room: \(whole)", &ok)
        let tight = CGRect(x: 10, y: 100, width: 431, height: 200)
        let small = CGSize(width: 207, height: 180)
        let mid = CGRect(x: 258, y: 150, width: 50, height: 44)
        let named = mid.union(CGRect(x: 212, y: 140, width: 141, height: 18))
        let squeezed = VegapunkSceneView.cardFrame(size: small, beside: named, hull: mid, in: tight, avoiding: .zero)
        check(tight.contains(squeezed) && squeezed.intersects(named) && !squeezed.intersects(mid),
              "a sea too narrow for that keeps the card off the hull, over some of the name: \(squeezed)", &ok)

        guard let sea = fullSea(&ok) else { return }
        checkTheCardsID(sea, &ok)
        var roomy = 0, centred = 0
        for width: CGFloat in [760, 451, 296] {
            let view = scene(sea, size: NSSize(width: width, height: max(300, min(440, width * 0.65))))
            for ship in sea.ships {
                view.pin(ship.id)
                settle(view)
                guard let shown = node(view, ship.id) else {
                    fail("\(ship.id) has no ship drawn at \(width)pt", &ok)
                    continue
                }
                let drawn = shown.debugReachFrame
                let card = view.card.frame
                check(!view.card.isHidden && view.bounds.contains(card)
                        && view.card.docked == VegapunkHoverCard.docks(inSea: width)
                        && view.card.route.isHidden == (view.card.docked || ship.card.progress == nil),
                      "at \(width)pt, \(ship.id)'s card \(card) is inside the sea, docked only when narrow", &ok)
                if !view.card.docked {
                    // The sea has room beside the whole ship where one side
                    // holds the card and its gap. Nothing here has a corner.
                    let room = VegapunkSceneView.cardRoom(size: view.bounds.size, clearance: view.clearance)
                    let fits = max(drawn.minX - room.minX, room.maxX - drawn.maxX)
                        >= card.width + VegapunkSceneView.cardGap
                    roomy += fits ? 1 : 0
                    // Option A's call waits at the very front of the inner
                    // ring, the middle of the sea. In a sea too narrow for a
                    // card on either side of the hull itself, no place in the
                    // room clears it: the card goes against the roomier
                    // side's edge and covers only the near end of its ship.
                    let hull = shown.drawnFrame
                    let besideHull = max(hull.minX - room.minX, room.maxX - hull.maxX)
                        >= card.width + VegapunkSceneView.cardGap
                    if fits || besideHull {
                        check(!card.intersects(hull) && (!fits || !card.intersects(drawn)),
                              "at \(width)pt, \(ship.id)'s card \(card) stays clear of its ship, and of its ring and "
                                + "its name where the sea has room beside them \(drawn)", &ok)
                    } else {
                        centred += 1
                        let roomier: CGFloat = hull.minX - room.minX >= room.maxX - hull.maxX ? room.minX : room.maxX
                        let edge = roomier == room.minX ? card.minX : card.maxX
                        let covered = card.intersection(hull).width
                        check(abs(edge - roomier) < 0.5 && covered < hull.width / 2,
                              "at \(width)pt, \(ship.id)'s ship is in the very middle of a sea too narrow for a card "
                                + "beside it, so its card \(card) sits against the roomier edge and covers "
                                + "\(covered) of its \(hull.width)pt hull, less than half", &ok)
                    }
                } else {
                    let room = VegapunkSceneView.cardRoom(size: view.bounds.size, clearance: view.clearance)
                    check(room.insetBy(dx: -0.5, dy: -0.5).contains(card),
                          "at \(width)pt, \(ship.id)'s docked card sits in the room above the band: \(card)", &ok)
                    let other = CGRect(x: card.minX, y: abs(card.minY - room.minY) < 0.5
                                        ? room.maxY - card.height : room.minY, width: card.width, height: card.height)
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
        check(roomy > 0, "fixture: some card had room beside its whole ship, so the check of its name can fail", &ok)
        check(centred > 0, "fixture: the call at the front of the inner ring has no clear place at 451pt, so the "
                + "roomier-edge check runs", &ok)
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

    /// FA-UX-14 (steering 003): a ship turning round an end of its lane read
    /// as a sheet of paper, squeezed to a sliver and opened out mirrored. It
    /// is drawn in three dimensions now, one picture each 7.5 degrees of
    /// heading. No picture may collapse: at every heading, every class and
    /// the outline ship are at least `widthFloor` of their side-on width and
    /// `heightFloor` of its height. And a sailing ship's keyframes show those
    /// pictures whole, mirrored or not, and never squeeze one.
    private static func checkShipsHaveDepth(_ ok: inout Bool) {
        print("\n-- FA-UX-14: a ship has depth at every heading, and never turns as a sliver --")
        let widthFloor: CGFloat = 0.3, heightFloor: CGFloat = 0.75
        let palette = VegapunkScenePalette.forTheme(.daylight)
        let ships: [(String, VegapunkEffort, VegapunkShip.Look)] = [
            ("sloop", VegapunkEffort(raw: "low"), .working), ("brig", VegapunkEffort(raw: "medium"), .working),
            ("frigate", VegapunkEffort(raw: "high"), .working), ("galleon", VegapunkEffort(raw: "max"), .needsYou),
            ("an unknown effort", .notKnown(word: nil), .working), ("the outline", VegapunkEffort(raw: "low"), .paused),
        ]
        for (name, effort, look) in ships {
            let turns = VegapunkShipTurns(effort: effort, look: look, palette: palette, pennant: palette.sail,
                                          width: 60, scale: 2)
            guard let side = turns.image(heading: 180).flatMap(inkBounds), let end = turns.image(heading: 90),
                  let endBounds = inkBounds(end), let sideImage = turns.image(heading: 180) else {
                fail("FA-UX-14: the \(name)'s pictures could not be drawn", &ok)
                continue
            }
            // The fixture's own power: end on really is narrower than side on.
            check(endBounds.width < side.width * 0.6 && differ(end, sideImage),
                  "FA-UX-14: the \(name) end on is \(endBounds.width)px wide against \(side.width)px side on, "
                    + "so it does not turn", &ok)
            var thin: [String] = []
            for step in 0..<72 {
                let heading = Double(step) * 5
                guard let bounds = turns.image(heading: heading).flatMap(inkBounds) else {
                    thin.append("\(heading): nothing drawn")
                    continue
                }
                if bounds.width < side.width * widthFloor || bounds.height < side.height * heightFloor {
                    thin.append("\(heading): \(Int(bounds.width))x\(Int(bounds.height))")
                }
            }
            check(thin.isEmpty && turns.drawnCount == VegapunkShipTurns.count,
                  "FA-UX-14: the \(name) collapses at \(thin) against \(Int(side.width))x\(Int(side.height)) "
                    + "side on (\(turns.drawnCount) pictures)", &ok)
        }

        // A sailing ship: every step's picture is drawn whole, mirrored or not.
        guard let sea = fullSea(&ok), let ship = sea.ships.first(where: { $0.isSailing }) else {
            fail("FA-UX-14: the fixture has no sailing ship", &ok)
            return
        }
        let node = VegapunkShipNode(ship: ship)
        let turns = VegapunkShipTurns(effort: ship.effort, look: ship.look, palette: palette, pennant: palette.sail,
                                      width: 50, scale: 2)
        node.restyle(turns: turns, palette: palette, scale: 2)
        let lane = VegapunkShipNode.Lane(centre: CGPoint(x: 300, y: 200), radii: CGSize(width: 200, height: 100),
                                         direction: 1, period: 84)
        node.place(on: lane, width: 50, now: 100)
        check(turns.drawnCount == 1, "FA-UX-14: a still ship drew \(turns.drawnCount) pictures, not one", &ok)
        node.setSailing(true, now: 100)
        // The pictures are drawn off the main thread, and the turn starts
        // when they are in.
        check(node.picture.animation(forKey: VegapunkShipNode.Key.turn) == nil && !turns.isComplete,
              "FA-UX-14: a ship set off with its pictures drawn on the main thread", &ok)
        VegapunkSnapshotSelfTest.spin { node.picture.animation(forKey: VegapunkShipNode.Key.turn) != nil }
        let pictures = (node.picture.animation(forKey: VegapunkShipNode.Key.turn) as? CAKeyframeAnimation)?.values ?? []
        let mirrors = (node.artGroup.animation(forKey: VegapunkShipNode.Key.facing) as? CAKeyframeAnimation)?.values
            as? [NSNumber] ?? []
        let wakes = (node.wakeTurn.animation(forKey: VegapunkShipNode.Key.wakeTurn) as? CAKeyframeAnimation)?.values
            as? [NSNumber] ?? []
        let steps = VegapunkShipNode.samplesPerTurn
        check(pictures.count == steps + 1 && pictures.allSatisfy { image($0) != nil },
              "FA-UX-14: a sailing ship's turn carries \(pictures.count) pictures, want \(steps + 1)", &ok)
        let widths = mirrors.map { abs($0.doubleValue) }
        check(mirrors.count == steps && widths.allSatisfy { abs($0 - 1) < 0.0001 }
                && Set(mirrors.map(\.doubleValue)) == [1, -1],
              "FA-UX-14: a sailing ship is squeezed rather than turned: its widths run from "
                + "\(widths.min() ?? 0) to \(widths.max() ?? 0)", &ok)
        check(wakes.count == steps + 1 && (wakes.map(\.doubleValue).min() ?? 1) < 0.1
                && (wakes.map(\.doubleValue).max() ?? 0) > 0.99,
              "FA-UX-14: the wake does not shorten as the ship turns end on", &ok)
        // The sails have depth of their own: end on, each still spans a good
        // share of its side-on width, where a flat sail is a line.
        var flat: [String] = []
        for (index, rig) in VegapunkShipModel.rigs.enumerated() {
            let hull = VegapunkShipModel.hull(for: index + 1)
            for sail in rig.sails {
                let side = VegapunkShipModel.sailShape(sail, hull: hull, camera: .init(heading: 180, origin: .zero))
                for heading in [90.0, 270.0] {
                    let end = VegapunkShipModel.sailShape(sail, hull: hull, camera: .init(heading: heading, origin: .zero))
                    let span: (([CGPoint]) -> CGFloat) = { ($0.map(\.x).max() ?? 0) - ($0.map(\.x).min() ?? 0) }
                    if span(end.outline) < span(side.outline) * 0.35 {
                        flat.append("class \(index + 1) at \(Int(heading)): \(span(end.outline)) of \(span(side.outline))")
                    }
                }
            }
        }
        check(flat.isEmpty, "FA-UX-14: a sail is flat end on: \(flat)", &ok)

        // A ship held at the end of its lane rests side on enough to read.
        var endOn: [String] = []
        for angle in stride(from: 0.0, to: 360, by: 5) {
            let berthed = VegapunkShipNode(ship: ship, berth: .init(lane: 0, angle: angle))
            berthed.restyle(turns: turns, palette: palette, scale: 2)
            berthed.place(on: lane, width: 50, now: 100)
            let facing = abs(cos(VegapunkShipNode.toRadians(berthed.heading)))
            if facing < Double(VegapunkShipNode.parkedFacing) - 0.001 { endOn.append("\(angle): \(berthed.heading)") }
        }
        check(endOn.isEmpty, "FA-UX-14: a still ship rests end on at \(endOn)", &ok)

        node.setSailing(false, now: 100 + lane.period * 0.25)
        check(node.picture.animationKeys() == nil && node.artGroup.animationKeys() == nil
                && image(node.picture.contents) != nil,
              "FA-UX-14: a ship told to hold still keeps turning, or shows no picture", &ok)
    }

    /// The box round a picture's ink (alpha over a tenth), in pixels.
    static func inkBounds(_ image: CGImage) -> CGRect? {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data),
              image.bitsPerPixel == 32 else { return nil }
        let row = image.bytesPerRow, width = image.width, height = image.height
        let alphaFirst = [CGImageAlphaInfo.premultipliedFirst, .first, .noneSkipFirst]
            .contains(CGImageAlphaInfo(rawValue: image.bitmapInfo.rawValue & CGBitmapInfo.alphaInfoMask.rawValue))
        let offset = alphaFirst == image.bitmapInfo.contains(.byteOrder32Little) ? 3 : 0
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where bytes[y * row + x * 4 + offset] > 25 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        guard maxX >= minX else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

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
        check(sailing() == [phase0] && running(),
              "on screen, the working ship sails, the call waits, and the wake, the beacon and the blink run: "
                + "\(sailing())", &ok)
        // Every "holds still" below counts to zero, so the count must see the
        // loops that run now, or each of those checks passes whatever runs.
        check(animations(in: view) > 0, "fixture: the count sees the loops that run (\(animations(in: view)))", &ok)
        if let place = node(view, phase0)?.container.animation(forKey: VegapunkShipNode.Key.place),
           let blink = view.island.eyes[0].animation(forKey: VegapunkIslandNode.Key.blink),
           let wake = node(view, phase0)?.wake.animation(forKey: VegapunkShipNode.Key.wake),
           let beacon = node(view, lockFix)?.ring.animation(forKey: VegapunkShipNode.Key.beacon) {
            check(place.duration == HelmMotion.Loop.workingLane && blink.duration == HelmMotion.Loop.blink
                    && wake.duration == HelmMotion.Loop.wake && beacon.duration == HelmMotion.Loop.beacon,
                  "every period is a HelmMotion.Loop token, and the working lane turns once a "
                    + "HelmMotion.Loop.workingLane", &ok)
            check([place, blink, wake, beacon].allSatisfy { $0.preferredFrameRateRange.maximum <= 30 },
                  "and no loop asks for more than 30 frames a second", &ok)
        } else {
            fail("a loop is missing, so its period cannot be read", &ok)
        }

        view.motionPaused = true
        check(animations(in: view) == 0 && view.nodes.allSatisfy { !$0.isSailing },
              "Pause motion holds every ship, light and loop still", &ok)
        view.motionPaused = false
        check(sailing() == [phase0] && running(), "and Resume lets it move again", &ok)

        HelmMotion.reducedOverrideForTests = true
        view.setActive(true)
        check(animations(in: view) == 0, "Reduce Motion holds it still", &ok)
        HelmMotion.reducedOverrideForTests = false
        view.setActive(true)
        check(sailing() == [phase0] && running(), "and it moves again when Reduce Motion is off", &ok)

        view.setActive(false)
        check(animations(in: view) == 0, "off screen it holds still (GL-13)", &ok)
        view.setActive(true)

        view.pin(scout)
        check(sailing().isEmpty && running(), "a pinned card stops the ships alone; the loops run on", &ok)
        view.pin(nil)
        check(sailing() == [phase0], "and the ships sail on when it is let go", &ok)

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
        let still = abs(cos(VegapunkShipNode.toRadians(lone.heading)))
        check(still >= Double(VegapunkShipNode.parkedFacing) - 0.001,
              "a still ship never parks end on: heading \(lone.heading)", &ok)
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
        check(!page.sceneSlot.isHidden && page.debugScene.nodes.count == 3, "a read draws the sea", &ok)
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
                           "VegapunkSceneArt.swift", "VegapunkHoverCard.swift", "VegapunkSceneModel.swift",
                           "VegapunkSceneWater.swift"]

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

    // MARK: 13-17 - the chart (Phase 6)

    /// In-flight tasks named `prefix` plus their place, whose projects are
    /// `projects` (nil: none), in `states` by turn, with each task in
    /// `questions` asking the captain, and the backlog rows `extra` after.
    static func chartSnapshot(_ projects: [String?], states: [String] = ["working"], questions: Set<Int> = [],
                              extra: [String] = [], prefix: String = "c") -> VegapunkFleetSnapshot? {
        VegapunkSnapshotSelfTest.decode(chartJSON(projects, states: states, questions: questions, extra: extra,
                                                  prefix: prefix))
    }

    /// `chartSnapshot`'s words, for a page that reads them itself.
    static func chartJSON(_ projects: [String?], states: [String] = ["working"], questions: Set<Int> = [],
                          extra: [String] = [], prefix: String = "c") -> String {
        var records: [String] = []
        var tasks: [String] = []
        for (index, project) in projects.enumerated() {
            let id = "\(prefix)\(index)"
            let repo = project.map { #", "repo": "\#($0)""# } ?? ""
            records.append(#"{"id": "\#(id)", "state": "in_flight", "structured": true, "title": "Task \#(id)"\#(repo)}"#)
            let key = project.map { #", "project": "\#($0)""# } ?? ""
            let state = #", "current_state": {"state": "\#(states[index % states.count])", "detail": "d"}"#
            let asks = questions.contains(index)
                ? #", "hints": {"open_decisions": [{"key": "q\#(index)", "summary": "Pick one?"}]}"# : ""
            tasks.append(#"{"id": "\#(id)"\#(key)\#(state)\#(asks)}"#)
        }
        return """
            {"schema": "fm-fleet-snapshot.v1", "generated": "2026-12-17T10:00:00Z",
             "backlog": {"records": [\((records + extra).joined(separator: ", "))]},
             "tasks": [\(tasks.joined(separator: ", "))]}
            """
    }

    /// A live captain hold: a call waiting on the captain, with its age as
    /// `hold_set`, as firstmate's day count, or neither.
    static func hold(_ id: String, set: String? = nil, days: Int? = nil, repo: String? = "a-proj") -> String {
        let setKey = set.map { #", "hold_set": "\#($0)""# } ?? ""
        let daysKey = days.map { #", "hold_age_days": \#($0)"# } ?? ""
        let repoKey = repo.map { #", "repo": "\#($0)""# } ?? ""
        let head = #"{"id": "\#(id)", "state": "queued", "structured": true, "title": "Call \#(id)", "kind": "captain""#
        let holdKeys = #", "hold_kind": "captain", "hold_bucket": "live", "hold_reason": "A or B""#
        return head + holdKeys + setKey + daysKey + repoKey + "}"
    }

    /// The sea and the chart of `snapshot`, read or failed.
    static func charted(_ snapshot: VegapunkFleetSnapshot, failed: Bool = false) -> (VegapunkSea, VegapunkChart)? {
        let reading: VegapunkReading = failed
            ? .failed(.notJSON, at: failedAt, last: snapshot, lastReadAt: readAt) : .read(snapshot, at: readAt)
        guard let sea = VegapunkSceneModel.sea(from: reading, clock: clock) else { return nil }
        return (sea, VegapunkChartModel.chart(sea, snapshot: snapshot, calendar: .current))
    }

    /// Eight projects and a ship with none: more than the chart has islands.
    static let crowdedProjects: [String?] = ["a-proj", "b-proj", "c-proj", "d-proj", "e-proj", "f-proj", "g-proj",
                                             "a-proj", nil, "b-proj", "a-proj", "h-proj"]
    static let mixedProjects: [String?] = ["grand-line", "firstmate", "devops-hub", "grand-line", nil, "firstmate",
                                           "grand-line", "devops-hub", "firstmate", "grand-line", "pramata-status",
                                           "firstmate"]

    static func mixedSnapshot(prefix: String = "c") -> VegapunkFleetSnapshot? {
        VegapunkSnapshotSelfTest.decode(mixedJSON(prefix: prefix))
    }

    static func mixedJSON(prefix: String = "c") -> String {
        chartJSON(mixedProjects, states: ["working", "blocked", "done"], questions: [1, 5],
                  extra: [hold("h1", set: "2026-12-11T09:00:00Z", repo: "grand-line")], prefix: prefix)
    }

    /// The fleets the layout is held to, at every size in `chartSizes`.
    static func chartFleets() -> [(String, VegapunkFleetSnapshot?)] {
        [
            ("full", VegapunkSnapshotSelfTest.fullSnapshot()),
            ("mixed", mixedSnapshot()),
            ("long names", mixedSnapshot(prefix: "grandline-a-long-crewmate-task-name-")),
            ("crowded", chartSnapshot(crowdedProjects)),
            ("one island, 20 ships", chartSnapshot(Array(repeating: "grand-line", count: 20), questions: [3])),
        ]
    }

    /// The page's narrowest chart (its 300pt floor), a narrow window, the
    /// usual ones, and the 440pt ceiling at its widest.
    static let chartSizes: [CGSize] = [CGSize(width: 296, height: 300), CGSize(width: 380, height: 300),
                                       CGSize(width: 460, height: 300), CGSize(width: 520, height: 338),
                                       CGSize(width: 760, height: 440), CGSize(width: 900, height: 440),
                                       CGSize(width: 1280, height: 440), CGSize(width: 1800, height: 440)]

    private static func checkTheChartsIslands(_ ok: inout Bool) {
        print("\n-- the chart: one island a project, the busiest kept, the rest shared --")
        typealias Model = VegapunkChartModel
        guard let snapshot = chartSnapshot(crowdedProjects, states: ["working", "blocked"], questions: [1]),
              let (sea, chart) = charted(snapshot) else {
            fail("the crowded fixture gave no chart", &ok)
            return
        }
        let ids = chart.islands.map(\.id)
        let expected = [Model.islandID("a-proj"), Model.islandID("b-proj"), Model.islandID("c-proj"),
                        Model.islandID("d-proj"), Model.othersID, Model.noProjectID]
        check(sea.ships.count == 12 && ids == expected,
              "eight projects and a ship with none make six islands: the two busiest, the first two of the "
                  + "rest, Other projects and No project: \(ids)", &ok)
        let others = chart.island(id: Model.othersID)
        let merged = ["flight:c4", "flight:c5", "flight:c6", "flight:c11"]
        check(others?.kind == .others && others?.projects == ["e-proj", "f-proj", "g-proj", "h-proj"]
                && others?.shipIDs == merged && others?.words == "4 ships in 4 projects",
              "Other projects holds the rest, in sailing order: \(String(describing: others))", &ok)
        let busiest = chart.island(id: Model.islandID("a-proj"))
        check(busiest?.shipIDs == ["flight:c0", "flight:c7", "flight:c10"]
                && chart.island(id: Model.islandID("b-proj"))?.words == "2 ships, 1 call",
              "an island holds its project's ships, and counts its calls", &ok)
        let loose = chart.island(id: Model.noProjectID)
        check(loose?.kind == .noProject && loose?.shipIDs == ["flight:c8"] && loose?.projects == [],
              "a ship whose row names no project has an island of its own, last", &ok)
        check(chart.island(holding: "flight:c9")?.id == Model.islandID("b-proj"), "a ship finds its island", &ok)

        let six: [String?] = ["a-proj", "b-proj", "c-proj", "d-proj", "e-proj", "f-proj"]
        if let fleet = chartSnapshot(six), let (_, roomy) = charted(fleet) {
            check(roomy.islands.count == 6 && roomy.island(id: Model.othersID) == nil,
                  "six projects, and no ship without one, keep six islands of their own", &ok)
        } else {
            fail("the six-project fixture gave no chart", &ok)
        }
        guard let (failedSea, failed) = charted(snapshot, failed: true) else {
            fail("the failed read gave no chart", &ok)
            return
        }
        let words = failed.island(id: Model.islandID("b-proj"))?.words
        check(failedSea.readFailed && words == "2 ships, states not known",
              "GL-14: under a failed read an island counts no calls, it says the states are not known: "
                  + "\(String(describing: words))", &ok)
        let failedSummary = "Sea chart: 6 islands, 12 ships. The last fleet read failed, so their states are not known."
        check(failed.summary == failedSummary, "and the chart says so: \(failed.summary)", &ok)
        check(chart.summary == "Sea chart: 6 islands, 12 ships." && VegapunkChart.scaleWords == "1 ship is 1 task",
              "the chart's own words: \(chart.summary)", &ok)
    }

    private static func checkTheLogPose(_ ok: inout Bool) {
        print("\n-- the Log Pose: the oldest call, or words for what is not known --")
        typealias Model = VegapunkChartModel
        guard let full = VegapunkSnapshotSelfTest.fullSnapshot(), let (_, chart) = charted(full) else {
            fail("the real-shaped fixture gave no chart", &ok)
            return
        }
        check(chart.pose.label == "Log Pose: oldest held call, 1d ago"
                && chart.pose.rowID == "hold:grandline-palette-call"
                && chart.pose.target == .island(Model.islandID("grand-line")),
              "the fixture: only the held call carries an age, so it is the oldest held call, on its project's "
                  + "island: \(chart.pose)", &ok)
        if let (_, failed) = charted(full, failed: true) {
            check(failed.pose.label == "Log Pose: not known" && failed.pose.target == .rest && failed.pose.rowID == nil,
                  "GL-14: a failed read says the oldest call is not known, and the needle rests", &ok)
        }
        if let quiet = chartSnapshot(["a-proj"]), let (_, calm) = charted(quiet) {
            check(calm.pose.label == "Log Pose: nothing waiting" && calm.pose.target == .rest,
                  "nothing waiting rests the needle and says so", &ok)
        }
        let agedCalls = [hold("h1", set: "2026-12-17T05:00:00Z"), hold("h2", set: "2026-12-15T10:00:00Z", repo: "b-proj")]
        if let aged = chartSnapshot(["a-proj", "b-proj"], extra: agedCalls), let (_, pose) = charted(aged) {
            check(pose.pose.rowID == "hold:h2" && pose.pose.label == "Log Pose: oldest call, 2d ago"
                    && pose.pose.target == .island(Model.islandID("b-proj")),
                  "every call carries an age: the oldest call, wherever it sits in the list: \(pose.pose)", &ok)
        }
        if let mixed = chartSnapshot(["a-proj"], questions: [0], extra: [hold("h1", days: 3)]),
           let (_, pose) = charted(mixed) {
            check(pose.pose.rowID == "hold:h1" && pose.pose.label == "Log Pose: oldest held call, 3 days ago",
                  "a question carries no age, so it is the oldest held call, by firstmate's own day count: "
                      + pose.pose.label, &ok)
        }
        if let question = chartSnapshot(["a-proj", "b-proj"], questions: [1]), let (_, pose) = charted(question) {
            check(pose.pose.label == "Log Pose: first call" && pose.pose.target == .ship("flight:c1")
                    && pose.pose.rowID == "question:c1:q1",
                  "no call carries an age: it points at the first call, on its ship: \(pose.pose)", &ok)
        }
        if let tie = chartSnapshot(["a-proj"], extra: [hold("h1", days: 0), hold("h2", days: 0, repo: nil)]),
           let (_, pose) = charted(tie) {
            check(pose.pose.rowID == "hold:h1" && pose.pose.label == "Log Pose: oldest call, today",
                  "a tie goes to the call higher in the list: \(pose.pose)", &ok)
        }
        if let away = chartSnapshot(["a-proj"], extra: [hold("h1", days: 1, repo: "z-proj")]),
           let (_, pose) = charted(away) {
            check(pose.pose.target == .dome, "a call with no island on the chart points at the dome", &ok)
        }
        let centre = CGPoint(x: 10, y: 10)
        let rest = VegapunkChartLayout.needleAngle(from: centre, to: nil)
        let east = VegapunkChartLayout.needleAngle(from: centre, to: CGPoint(x: 20, y: 10))
        let south = VegapunkChartLayout.needleAngle(from: centre, to: CGPoint(x: 10, y: 0))
        check(rest == .pi / 2 && abs(east) < 0.0001 && abs(south + .pi / 2) < 0.0001,
              "the needle rests north, and points east and south at points there", &ok)
    }

    /// Whether `box` reaches inside the ellipse of `radii` round `centre`,
    /// by points along its edges.
    static func box(_ box: CGRect, touches centre: CGPoint, radii: CGSize) -> Bool {
        let steps = 16
        for index in 0...steps {
            let t = CGFloat(index) / CGFloat(steps)
            let points = [CGPoint(x: box.minX + box.width * t, y: box.minY),
                          CGPoint(x: box.minX + box.width * t, y: box.maxY),
                          CGPoint(x: box.minX, y: box.minY + box.height * t),
                          CGPoint(x: box.maxX, y: box.minY + box.height * t)]
            for point in points {
                let dx = (point.x - centre.x) / max(radii.width, 0.001)
                let dy = (point.y - centre.y) / max(radii.height, 0.001)
                if dx * dx + dy * dy < 1 { return true }
            }
        }
        return false
    }

    private static func checkTheChartsLayout(_ ok: inout Bool) {
        print("\n-- the chart's layout: every fleet at every size --")
        let metrics = VegapunkChartView(frame: .zero).metrics
        let below = VegapunkShipNode.anchor.y
        for (name, snapshot) in chartFleets() {
            guard let snapshot, let (sea, chart) = charted(snapshot) else {
                fail("the \(name) fixture gave no chart", &ok)
                continue
            }
            for size in chartSizes {
                // The chart as the view draws it at this size: regrouped to
                // fit, and laid out with its own words' widths.
                let at = "\(name) at \(Int(size.width))x\(Int(size.height))"
                let shown = VegapunkChartView.fitted(chart, sea: sea, size: size, metrics: metrics)
                let widths = VegapunkChartView.widths(for: shown)
                let place = VegapunkChartLayout.place(shown, size: size, metrics: metrics, widths: widths)
                checkPlace(place, chart: shown, metrics: metrics, below: below, at: at, &ok)
                let ships = shown.islands.reduce(0) { $0 + $1.shipIDs.count }
                check(ships == sea.ships.count, "\(at): every ship is on an island (\(ships) of \(sea.ships.count))",
                      &ok)
                let narrow = place.islands.filter { $0.cell.width + 0.5 < widths.island + 4 }.map(\.id)
                check(narrow.isEmpty, "\(at): every cell holds the widest label (\(widths.island)) whole: \(narrow)",
                      &ok)
            }
        }
        // A chart too narrow for every island's words regroups them, and a
        // wide one keeps them all.
        if let mixed = mixedSnapshot(), let (sea, chart) = charted(mixed) {
            let size = CGSize(width: 380, height: 300)
            let shown = VegapunkChartView.fitted(chart, sea: sea, size: size, metrics: metrics)
            let room = VegapunkChartLayout.islandRoom(size: size, metrics: metrics,
                                                      widths: VegapunkChartView.widths(for: shown))
            let ids = shown.islands.map(\.id)
            check(chart.islands.count == 5 && ids.count < 5 && ids.count <= room
                    && ids.contains(VegapunkChartModel.othersID),
                  "at 380x300 the five islands regroup into \(room) or fewer, the rest in Other projects: \(ids)", &ok)
            let wide = VegapunkChartView.fitted(chart, sea: sea, size: CGSize(width: 900, height: 440),
                                                metrics: metrics)
            check(wide == chart, "at 900x440 the chart keeps every island", &ok)
        }
        // Regrouping keeps the busiest projects, never goes under two
        // islands, and moves the Log Pose's island with its project.
        let extra = [hold("h9", set: "2026-12-01T09:00:00Z", repo: "pramata-status")]
        if let fleet = chartSnapshot(mixedProjects, questions: [1], extra: extra), let (sea, chart) = charted(fleet) {
            let three = VegapunkChartModel.regrouped(chart, sea: sea, limit: 3)
            let one = VegapunkChartModel.regrouped(chart, sea: sea, limit: 1)
            check(chart.pose.target == .island(VegapunkChartModel.islandID("pramata-status")),
                  "fixture: the Log Pose points at pramata-status's island", &ok)
            check(three.islands.map(\.id) == [VegapunkChartModel.islandID("grand-line"), VegapunkChartModel.othersID,
                                              VegapunkChartModel.noProjectID]
                    && three.islands[1].projects.sorted() == ["devops-hub", "firstmate", "pramata-status"],
                  "three islands keep the busiest project, then Other projects and No project: "
                      + "\(three.islands.map(\.id))", &ok)
            check(three.pose.target == .island(VegapunkChartModel.othersID) && three.pose.rowID == chart.pose.rowID,
                  "the Log Pose follows pramata-status into Other projects: \(three.pose.target)", &ok)
            check(one.islands.count == 2, "a limit under two still draws two islands: \(one.islands.map(\.id))", &ok)
        }
        // A low chart gives the scale's corner to its islands, so each still
        // shows a ship with its "more in the list" line. A roomy one keeps
        // its legend.
        if let mixed = mixedSnapshot(), let (_, chart) = charted(mixed) {
            let low = VegapunkChartLayout.place(chart, size: CGSize(width: 460, height: 300), metrics: metrics)
            let roomy = VegapunkChartLayout.place(chart, size: CGSize(width: 760, height: 440), metrics: metrics)
            let hiding = low.islands.filter { $0.hidden > 0 }.count
            check(low.scaleBar == nil && hiding > 0, "at 460x300 the islands take the scale's corner, and "
                      + "\(hiding) of them leave ships to the list", &ok)
            check(roomy.scaleBar != nil, "at 760x440 the scale keeps its corner", &ok)
        }
        // An island that cannot show every ship keeps its call, and sails
        // it last. The call is late in the sailing order, so the rule is
        // what keeps it.
        if let crowd = chartSnapshot(Array(repeating: "grand-line", count: 20), questions: [17]),
           let (_, chart) = charted(crowd) {
            let small = VegapunkChartLayout.place(chart, size: CGSize(width: 460, height: 300), metrics: metrics)
            let island = small.islands.first
            check((island?.hidden ?? 0) > 0 && island?.anchors.last?.shipID == "flight:c17",
                  "a crowded island leaves ships to the list but keeps its call, last round the island: "
                      + "\(island?.anchors.map(\.shipID) ?? [])", &ok)
        }
        // The cells: an arrangement whose rows hold a ship over its island
        // beats a squarer one whose rows do not.
        let region = CGRect(x: 0, y: 0, width: 364, height: 200)
        let free = VegapunkChartLayout.cells(count: 5, in: region)
        let tall = VegapunkChartLayout.cells(count: 5, in: region, minimumHeight: 107)
        check(free.first?.height == 100 && tall.first?.height == 200,
              "fixture and rule: five islands in a low region take one row of five rather than two rows too low "
                  + "for a ship (\(String(describing: free.first)) against \(String(describing: tall.first)))", &ok)
        let low = VegapunkChartLayout.cells(count: 3, in: CGRect(x: 0, y: 0, width: 300, height: 90),
                                            minimumHeight: 107)
        check(low.count == 3 && low.allSatisfy { $0.height == 90 },
              "a region too low for any row keeps one row, the tallest there is", &ok)
        check(VegapunkShipNode.tagLift == VegapunkShipNode.bracketReach.top,
              "a tag over a hull clears the lit brackets: \(VegapunkShipNode.tagLift)", &ok)
    }

    private static func checkPlace(_ place: VegapunkChartLayout.Place, chart: VegapunkChart,
                                   metrics: VegapunkChartLayout.Metrics, below: CGFloat, at: String,
                                   _ ok: inout Bool) {
        let paper = place.paper.insetBy(dx: -0.5, dy: -0.5)
        let ship = CGSize(width: place.shipWidth, height: (place.shipWidth * metrics.shipAspect).rounded())
        let lift = ship.height * VegapunkShipNode.tagLift + metrics.tagGap
        var hulls: [(String, CGRect)] = []
        var counted = 0
        for island in place.islands {
            counted += island.anchors.count + island.hidden
            let reach = CGSize(width: island.radii.width * 1.06, height: island.radii.height * 1.06)
            check(paper.contains(island.cell), "\(at): \(island.id)'s cell is on the paper", &ok)
            check(!island.anchors.isEmpty, "\(at): \(island.id) shows at least one of its ships", &ok)
            var lowest = CGFloat.infinity
            for anchor in island.anchors {
                // Every tag on the chart is one line.
                let tag = metrics.tagHeight
                let hull = CGRect(x: anchor.point.x - ship.width / 2, y: anchor.point.y - ship.height * below,
                                  width: ship.width, height: ship.height)
                hulls.append((anchor.shipID, hull))
                if !paper.contains(hull) { fail("\(at): \(anchor.shipID) is off the paper (\(hull))", &ok) }
                if box(hull, touches: island.centre, radii: reach) {
                    fail("\(at): \(anchor.shipID) is drawn on its island", &ok)
                }
                if anchor.tagAbove != (anchor.point.y >= island.centre.y) {
                    fail("\(at): \(anchor.shipID)'s tag hangs toward its island", &ok)
                }
                if anchor.tagAbove {
                    if hull.maxY + lift + tag > island.cell.maxY + 0.5 {
                        fail("\(at): \(anchor.shipID)'s tag over it leaves its cell", &ok)
                    }
                    lowest = min(lowest, hull.minY)
                } else {
                    lowest = min(lowest, hull.minY - metrics.tagGap - tag)
                }
            }
            let islandFoot = island.centre.y - island.radii.height
            check(island.label.maxY <= islandFoot - 4 + 0.5 && island.label.maxY <= lowest - 2 + 0.5,
                  "\(at): \(island.id)'s label is under its island, every hull beside it, and every tag hanging "
                      + "below one", &ok)
            check(island.label.minY >= island.cell.minY - 0.5,
                  "\(at): \(island.id)'s label stays in its cell (\(island.label) in \(island.cell))", &ok)
        }
        let total = chart.islands.reduce(0) { $0 + $1.shipIDs.count }
        check(counted == total, "\(at): every ship is drawn, or counted under its island (\(counted) of \(total))", &ok)
        var overlaps: [String] = []
        for (index, (id, hull)) in hulls.enumerated() {
            for (other, otherHull) in hulls[(index + 1)...] {
                let shared = hull.intersection(otherHull)
                if shared.width > 0.5 && shared.height > 0.5 { overlaps.append("\(id)/\(other)") }
            }
        }
        check(overlaps.isEmpty, "\(at): no two hulls overlap \(overlaps)", &ok)
        let cells = place.islands.map(\.cell)
        for (index, cell) in cells.enumerated() {
            for other in cells[(index + 1)...] {
                let shared = cell.intersection(other)
                if shared.width > 0.5 && shared.height > 0.5 { fail("\(at): two cells overlap", &ok) }
            }
        }
        let r = place.roseRadius
        let rose = CGRect(x: place.roseCentre.x - r, y: place.roseCentre.y - r, width: 2 * r, height: 2 * r)
        let scale = place.scaleBar.map { paper.contains($0) } ?? true
        let parts = paper.contains(place.dome) && paper.contains(rose) && scale
        check(parts && !rose.intersects(place.domeLabel),
              "\(at): the dome, the rose and the scale bar are on the paper, the rose clear of the dome's name", &ok)
    }

    /// The chart's view of `snapshot`, laid out at `size` with no window.
    static func chartView(_ snapshot: VegapunkFleetSnapshot, size: CGSize = CGSize(width: 900, height: 440),
                          theme: HelmTheme = .dusk, failed: Bool = false) -> VegapunkChartView? {
        guard let (sea, chart) = charted(snapshot, failed: failed) else { return nil }
        let view = VegapunkChartView(frame: NSRect(origin: .zero, size: size))
        view.render(chart, sea: sea, theme: theme)
        settle(view)
        return view
    }

    private static func checkTheChartsWords(_ ok: inout Bool) {
        print("\n-- the chart's words: halos, never covered by a tag, and tags kept on the paper --")
        let paint = VegapunkChartPaint.forTheme(.dusk)
        var slid = 0
        for (name, snapshot) in chartFleets() {
            for size in chartSizes {
                let at = "\(name) at \(Int(size.width))x\(Int(size.height))"
                guard let snapshot, let view = chartView(snapshot, size: size), let chart = view.chart,
                      let place = view.place else {
                    fail("\(at): no chart was drawn", &ok)
                    continue
                }
                check(view.bounds.size == size, "\(at): fixture: the chart keeps its size (\(view.bounds.size))", &ok)
                slid += checkTheWords(view, chart: chart, place: place, paint: paint, at: at, &ok)
            }
        }
        check(slid > 0, "fixture: a long name by the paper's edge had a tag to slide (\(slid))", &ok)

        // Too many ships for their island: hidden, and counted in words.
        let crowd = chartSnapshot(Array(repeating: "grand-line", count: 20), questions: [3])
        guard let crowd, let small = chartView(crowd, size: CGSize(width: 460, height: 300)),
              let spot = small.place?.islands.first else {
            fail("the crowded fixture drew no chart", &ok)
            return
        }
        let shown = small.nodes.filter { !$0.container.isHidden }.count
        let words = small.debugLabel(spot.id)?.text ?? ""
        check(spot.hidden > 0 && shown == 20 - spot.hidden && words.hasSuffix("\n\(spot.hidden) more in the list"),
              "a small chart hides the ships that do not fit and says how many, on a line of its own "
                  + "(\(spot.hidden) hidden): \(words)", &ok)
    }

    /// The words on one chart. Returns how many lit tags slid along to stay
    /// on the paper.
    private static func checkTheWords(_ view: VegapunkChartView, chart: VegapunkChart,
                                      place: VegapunkChartLayout.Place, paint: VegapunkChartPaint, at: String,
                                      _ ok: inout Bool) -> Int {
        let paper = place.paper.insetBy(dx: -0.5, dy: -0.5)
        var islandWords: [(String, CGRect)] = []
        for island in chart.islands {
            guard let label = view.debugLabel(island.id), let spot = place.island(island.id) else {
                fail("\(at): \(island.id) has no label", &ok)
                continue
            }
            let more = spot.hidden > 0 ? "\n\(spot.hidden) more in the list" : ""
            if label.text != island.name + "\n" + island.lines.joined(separator: "\n") + more || label.filled {
                fail("\(at): \(island.id)'s label reads \(label.text)", &ok)
            }
            let halo = same(view.debugLabelBackground(island.id), paint.paper)
            if !view.debugLabelIsUnderTheShips(island.id) || !halo {
                fail("\(at): \(island.id)'s words lose their halo of paper, or their place over the grid and "
                        + "the routes and under the ships", &ok)
            }
            if !paper.contains(label.frame) { fail("\(at): \(island.id)'s label is off the paper", &ok) }
            islandWords.append((island.id, label.frame))
        }
        var fixed: [(String, CGRect)] = []
        for target in [VegapunkChartView.domeTarget, VegapunkChartView.poseTarget] {
            if let label = view.debugLabel(target) { fixed.append((target, label.frame)) }
        }
        if let scale = view.debugScaleLabelFrame { fixed.append(("the scale", scale)) }
        fixed.append(("the dome", place.dome))
        for (index, (id, frame)) in islandWords.enumerated() {
            for (other, otherFrame) in islandWords[(index + 1)...] + fixed where frame.intersects(otherFrame) {
                fail("\(at): \(id)'s label overlaps \(other)'s (\(frame) on \(otherFrame))", &ok)
            }
        }
        // At rest: a call's "needs you" tag never covers an island's words.
        for node in view.nodes {
            guard let tag = node.debugTagFrame else { continue }
            for (id, frame) in islandWords where tag.intersects(frame) {
                fail("\(at): \(node.id)'s tag covers \(id)'s words (\(tag) on \(frame))", &ok)
            }
        }
        // Each ship lit in turn: its tag hangs away from its island, never
        // over its island's words, on the paper, and one line tall, which is
        // all the layout keeps for it.
        let line = view.metrics.tagHeight + 0.5
        var slid = 0
        for node in view.nodes where !node.container.isHidden {
            view.light(node.id)
            guard let tag = node.debugTagFrame, let anchor = place.anchor(node.id) else {
                fail("\(at): lit, \(node.id) shows no tag", &ok)
                continue
            }
            let away = anchor.tagAbove ? tag.minY > anchor.point.y : tag.maxY < anchor.point.y
            if node.tagAbove != anchor.tagAbove || !away {
                fail("\(at): lit, \(node.id)'s tag hangs toward its island", &ok)
            }
            if !paper.contains(tag) { fail("\(at): lit, \(node.id)'s tag runs off the paper (\(tag))", &ok) }
            if tag.height > line { fail("\(at): lit, \(node.id)'s tag is \(tag.height) tall, over a line", &ok) }
            if abs(tag.midX - anchor.point.x) > 1 { slid += 1 }
            let own = chart.island(holding: node.id)?.id
            for (id, frame) in islandWords where id == own && tag.intersects(frame) {
                fail("\(at): lit, \(node.id)'s tag covers its island's words", &ok)
            }
        }
        view.light(nil)
        return slid
    }

    private static func checkTheChartsMarks(_ ok: inout Bool) {
        print("\n-- the chart's view: pick, pin, the needle, the press, paint, and nothing moves --")
        guard let snapshot = mixedSnapshot(), let view = chartView(snapshot), let chart = view.chart,
              let place = view.place else {
            fail("the mixed fixture drew no chart", &ok)
            return
        }
        let grandLine = VegapunkChartModel.islandID("grand-line")
        let own = Set(chart.island(id: grandLine)?.shipIDs ?? [])
        check(own.count == 4 && view.nodes.count == 12, "fixture: grand-line holds four of twelve ships", &ok)
        let calls = view.nodes.filter { $0.ship.look == .needsYou }
        let rest = view.nodes.filter { $0.ship.look != .needsYou }
        check(calls.count == 2 && calls.allSatisfy { $0.debugTagFrame != nil }
                && rest.allSatisfy { $0.debugTagFrame == nil },
              "with nothing picked, only the calls show a tag", &ok)
        check(calls.allSatisfy { $0.container.zPosition == VegapunkShipNode.frontDepth + 1 }
                && rest.allSatisfy { $0.container.zPosition == VegapunkShipNode.frontDepth },
              "a ship with its tag out stands in front of the others", &ok)
        if let call = calls.first {
            let resting = call.debugTagFrame?.width ?? 0
            view.light(call.id)
            let lit = call.debugTagFrame ?? .zero
            check(call.tagMode == .inline && lit.height <= view.metrics.tagHeight + 0.5 && lit.width > resting,
                  "a lit call keeps its name and needs you on one line (\(lit.size))", &ok)
            view.light(nil)
            check(call.tagMode == .callOnly, "and at rest it says needs you alone", &ok)
        }

        check(view.press(grandLine) && view.focusedIslandID == grandLine, "pressing an island picks it", &ok)
        let dimmed = Set(view.nodes.filter { $0.container.opacity == VegapunkChartView.dimmedOpacity }.map(\.id))
        let others = Set(view.nodes.map(\.id)).subtracting(own)
        check(dimmed == others && view.debugLabel(grandLine)?.filled == true,
              "a picked island dims every other project's ships and fills its own name", &ok)
        let picked = view.debugElements.first { $0.target == grandLine }?.accessibilityLabel() ?? ""
        check(picked.hasSuffix("Picked: the other projects are dimmed."),
              "VoiceOver hears that the island is picked: \(picked)", &ok)
        let released = view.press(grandLine)
        let bright = view.nodes.allSatisfy { $0.container.opacity == 1 }
        check(released && view.focusedIslandID == nil && bright && view.debugLabel(grandLine)?.filled == false,
              "pressing it again lets it go", &ok)

        guard let first = view.nodes.first?.id else { return }
        check(view.press(first) && view.pinnedID == first && !view.card.isHidden, "pressing a ship pins its card", &ok)
        view.release()
        check(view.pinnedID == nil && view.card.isHidden, "letting the chart go clears the pin", &ok)

        var opened: [String] = []
        view.onOpenCall = { opened.append($0) }
        check(view.press(VegapunkChartView.poseTarget) && opened == ["hold:h1"] && chart.pose.rowID == "hold:h1",
              "pressing the Log Pose opens the call it points at: \(opened)", &ok)

        let targets = view.debugElements.map(\.target)
        let ships = view.nodes.filter { !$0.container.isHidden }.map(\.id)
        let order = [VegapunkChartView.domeTarget] + chart.islands.map(\.id) + ships + [VegapunkChartView.poseTarget]
        check(targets == order, "VoiceOver reads the dome, every island, every ship shown and the Log Pose", &ok)
        check(view.accessibilityLabel() == chart.summary && view.accessibilityRole() == .group,
              "the chart is a group named by its summary", &ok)

        guard let point = view.target(of: chart.pose.target) else {
            fail("the pose's call is not on the chart", &ok)
            return
        }
        let expected = atan2(point.y - place.roseCentre.y, point.x - place.roseCentre.x)
        let drawn = view.needle.affineTransform()
        let turned = atan2(drawn.b, drawn.a)
        check(abs(view.needleAngle - expected) < 0.001 && abs(turned - expected) < 0.001,
              "the needle is turned toward the call (\(turned) against \(expected))", &ok)
        if let failed = chartView(snapshot, failed: true) {
            let rested = failed.needle.affineTransform()
            check(abs(atan2(rested.b, rested.a) - .pi / 2) < 0.001 && failed.chart?.pose.target == .rest,
                  "GL-14: under a failed read the needle rests north", &ok)
        }

        check(view.debugCoastIsDashed(VegapunkChartModel.noProjectID) && !view.debugCoastIsDashed(grandLine),
              "ships with no project have a dashed coast, a project a solid one", &ok)
        check(animations(under: view.stage.superlayer) == 0 && view.nodes.allSatisfy { !$0.loopsRunning },
              "GL-13: the chart runs nothing, not one loop, while it is open", &ok)

        let night = VegapunkChartPaint.forTheme(.dusk)
        let day = VegapunkChartPaint.forTheme(.daylight)
        check(!same(night.paper.cgColor, day.paper), "fixture: the night and day papers differ", &ok)
        check(same(view.debugPaperColor, night.paper) && same(view.debugNeedleColor, night.needle)
                && same(view.debugGridColor, night.line),
              "under Dusk the chart takes the night paper, line and needle", &ok)
        view.applyTheme(.daylight)
        check(same(view.debugPaperColor, day.paper) && same(view.debugNeedleColor, day.needle)
                && same(view.debugLabelBackground(grandLine), day.paper),
              "a theme change repaints the paper, the needle and every halo for the day", &ok)
        check(animations(under: view.stage.superlayer) == 0, "and it runs nothing (GL-24)", &ok)
    }

    /// The chart is still: its files start no animation of their own.
    private static func checkTheChartRunsNoLoops(_ ok: inout Bool) {
        print("\n-- source guard: the chart's files start no animation --")
        guard let root = SelfTestSources.appSourceDirectory() else {
            fail("the app's sources could not be found, so the guard cannot run", &ok)
            return
        }
        var read = 0
        for file in ["VegapunkChartView.swift", "VegapunkChartModel.swift"] {
            guard let text = try? String(contentsOf: root.appendingPathComponent(file), encoding: .utf8) else {
                fail("\(file) could not be read", &ok)
                continue
            }
            read += 1
            for (number, line) in text.components(separatedBy: "\n").enumerated() {
                let code = line.components(separatedBy: "//").first ?? line
                for word in ["CABasicAnimation", "CAKeyframeAnimation", "CASpringAnimation", "repeatCount",
                             "setLoops(true"] where code.contains(word) {
                    fail("\(file):\(number + 1) starts an animation (\(word))", &ok)
                }
            }
        }
        check(read == 2, "fixture: the guard read both of the chart's files", &ok)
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
