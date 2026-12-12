// Grand Line - native macOS app.
//
// D-02 of full review 4: DevOps Hub's managed dev servers.
// Run with `FM_RUN_DEV_SERVER_TESTS=1 .build/debug/GrandLine`.
//
// Headless, but it runs real child processes - `/bin/sh`, `printf`, `sleep`
// and `exit`, nothing that touches the network or the captain's files - so
// the claims about process groups are tested against the kernel, not a fake.
//
// What it pins:
//
//  - **The log is bounded**: the last 2,000 lines, each cut at 2,000
//    characters, with the dropped count kept.
//  - **The address a server prints** is found, colour codes and all.
//  - **The crash rule**: three in two minutes, then it is left stopped.
//  - **Stop takes the whole process group**, including a grandchild the
//    command started, and does it inside the grace period.
//  - **A crash loop stops itself** with the last line and the exit code.
//  - **The watchdog**: when the process it watches goes away, the group goes
//    too - the case of Grand Line crashing with a server running.
//  - **Through the registry**: a dev server project starts, reports its
//    address as its origin, and `stopAll(reason: .quit)` leaves nothing
//    running.
//  - **The sheet's rules**: a dev server may leave its port empty and must
//    have a command.
//  - **Quit waits once for all of them** (FR5-PF-04 of full review 5): three
//    servers that ignore SIGTERM cost one grace period at quit, not three in
//    a row, and none of them is left running.
//  - **The sheet and the card say what a dev server is** (FR5-S-03 of full
//    review 5): its own port and command captions, no "Allow my browser",
//    "Reachable from your network" on the card of a server that printed
//    0.0.0.0 or [::], and one confirmation of the command when it is set to
//    start with Grand Line.

#if FM_SELFTESTS

import AppKit
import Darwin

enum DevServerSelfTest {

    static func run() -> Bool {
        var ok = true
        let cases: [(String, () -> String?)] = [
            ("the log is bounded", test_logBounded),
            ("the printed address is found", test_detectedPort),
            ("crash rule", test_crashRule),
            ("stop takes the whole group", test_stopTakesGroup),
            ("a crash loop stops itself", test_crashLoop),
            ("the group goes when its parent does", test_watchdog),
            ("through the registry, and quit leaves nothing", test_registry),
            ("the sheet's rules", test_sheetRules),
            ("restart waits for the old server to go", test_restartWaits),
            ("output split mid-character or mid-marker", test_outputSplits),
            ("quit waits once for every dev server", test_quitWaitsOnce),
            ("a server on every interface is reachable from the network", test_networkReach),
            ("the sheet's dev server captions", test_sheetCaptions),
            ("start at launch asks once, with the command", test_launchConfirmation),
        ]
        for (name, body) in cases {
            if let failure = body() { fail("[dev-server] \(name): \(failure)", &ok) } else { print("[dev-server] PASS \(name)") }
        }
        print(ok ? "[dev-server] ALL PASS" : "[dev-server] FAILED")
        return ok
    }

    static func pump(_ seconds: TimeInterval, until: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while !until() {
            if Date() >= deadline { return false }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return true
    }

    static func groupAlive(_ pid: pid_t) -> Bool { killpg(pid, 0) == 0 }

    static func scratchFolder() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dev-server-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func project(_ command: String, folder: URL, restarts: Bool = true) -> LocalProject {
        var p = LocalProject(id: "checkout-web", name: "checkout-web", kind: .devServer, folderOverride: folder.path,
                             port: 0, opensWhenReady: true, startsAtLaunch: false, lastRun: nil)
        p.command = command
        p.restartsOnCrash = restarts
        return p
    }

    // MARK: Cases

    static func test_logBounded() -> String? {
        var log = DevServerLog()
        for i in 0..<2_500 { log.append("line \(i)\n") }
        guard log.lines.count == DevServerLog.logLineLimit, log.dropped == 500 else {
            return "kept \(log.lines.count), dropped \(log.dropped)"
        }
        guard log.lines.first == "line 500", log.lines.last == "line 2499" else { return "the wrong end was kept" }
        log.append(String(repeating: "x", count: 5_000) + "\n")
        guard let last = log.lines.last, last.count == DevServerLog.logLineLength + 1 else {
            return "a long line was kept at \(log.lines.last?.count ?? 0) characters"
        }
        var partial = DevServerLog()
        partial.append("VITE re")
        partial.append("ady\n")
        return partial.lines == ["VITE ready"] ? nil : "a line split across reads became \(partial.lines)"
    }

    static func test_detectedPort() -> String? {
        let cases: [(String, UInt16?)] = [
            ("  \u{1B}[32m➜\u{1B}[39m  \u{1B}[1mLocal\u{1B}[22m:   \u{1B}[36mhttp://localhost:\u{1B}[1m5173\u{1B}[22m/\u{1B}[39m", 5173),
            ("Listening on http://127.0.0.1:3000", 3000),
            ("ready - started server on 0.0.0.0:3000, url: http://0.0.0.0:3000", 3000),
            ("  - Network: http://192.168.1.4:5173/", nil),
            ("compiled successfully", nil),
        ]
        for (line, expected) in cases where DevServerRules.detectedPort(in: line) != expected {
            return "\(line.debugDescription) read \(String(describing: DevServerRules.detectedPort(in: line)))"
        }
        return nil
    }

    static func test_crashRule() -> String? {
        let now = Date()
        guard DevServerRules.shouldRestart(crashes: [], now: now, restartsOnCrash: true) else { return "the first crash should restart" }
        let two = [now.addingTimeInterval(-30), now.addingTimeInterval(-10)]
        guard DevServerRules.shouldRestart(crashes: two, now: now, restartsOnCrash: true) else { return "the third crash should restart" }
        let three = two + [now.addingTimeInterval(-5)]
        guard !DevServerRules.shouldRestart(crashes: three, now: now, restartsOnCrash: true) else { return "the fourth crash should not" }
        let old = [now.addingTimeInterval(-400), now.addingTimeInterval(-300), now.addingTimeInterval(-200)]
        guard DevServerRules.shouldRestart(crashes: old, now: now, restartsOnCrash: true) else { return "old crashes should not count" }
        return DevServerRules.shouldRestart(crashes: [], now: now, restartsOnCrash: false) ? "restarts off still restarted" : nil
    }

    static func test_stopTakesGroup() -> String? {
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // A grandchild (`sleep` started by the command's own shell) is the
        // shape `npm run dev` -> `vite` has.
        let supervisor = DevServerSupervisor(project: project("printf '  Local: http://localhost:5173/\\n'; sleep 60 & wait", folder: folder))
        supervisor.start()
        guard pump(5, until: { supervisor.detectedPort != nil }) else { return "no address was found: \(supervisor.log.lines)" }
        guard case .running = supervisor.phase else { return "phase \(supervisor.phase)" }
        guard let pid = supervisor.pid, groupAlive(pid) else { return "the group is not running" }
        let started = Date()
        supervisor.stop(wait: true)
        guard !groupAlive(pid) else { return "the group outlived Stop" }
        guard Date().timeIntervalSince(started) <= DevServerRules.killGrace + 1 else { return "Stop took too long" }
        return nil
    }

    static func test_crashLoop() -> String? {
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let supervisor = DevServerSupervisor(project: project("echo \"ModuleNotFoundError: No module named 'fastapi'\"; exit 3", folder: folder))
        supervisor.readyWithoutAddressAfter = 30
        supervisor.start()
        guard pump(12, until: { if case .crashLooped = supervisor.phase { return true }; return false }) else {
            return "it never stopped itself: \(supervisor.phase), \(supervisor.log.lines.suffix(4))"
        }
        guard case .crashLooped(let line, let code, _) = supervisor.phase else { return "phase" }
        guard supervisor.restarts == DevServerRules.maxCrashes else { return "restarted \(supervisor.restarts) times" }
        guard line == "ModuleNotFoundError: No module named 'fastapi'" else { return "last line \(line ?? "nil")" }
        return code == 3 ? nil : "exit code \(String(describing: code))"
    }

    static func test_watchdog() -> String? {
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // A stand-in for Grand Line: a process that exits in a second.
        let standIn = DevServerProcess(command: "sleep 1", folder: folder)
        standIn.parentPID = getpid()
        do { try standIn.start() } catch { return "could not start the stand-in: \(error)" }
        let server = DevServerProcess(command: "sleep 60", folder: folder)
        server.parentPID = standIn.pid
        do { try server.start() } catch { return "could not start the server: \(error)" }
        let pid = server.pid
        guard groupAlive(pid) else { return "the server is not running" }
        // The stand-in's own group exits after `sleep 1`; within a couple of
        // watchdog ticks the server's group should follow.
        guard pump(6, until: { !groupAlive(pid) }) else {
            server.stopAndWait()
            return "the server's group outlived the process it watches"
        }
        return nil
    }

    static func test_registry() -> String? {
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = folder.appendingPathComponent("local-projects.json")
        let registry = LocalProjectRegistry(storeURL: store)
        guard let added = registry.add(project("printf 'ready on http://127.0.0.1:4321\\n'; sleep 60", folder: folder)) else {
            return "the registry refused a dev server with port 0"
        }
        registry.start(added.id)
        guard pump(5, until: { registry.state(of: added.id).isRunning && registry.devServer(of: added.id)?.detectedPort != nil }) else {
            return "never running: \(registry.state(of: added.id))"
        }
        guard registry.origin(of: added.id)?.absoluteString == "http://localhost:4321/" else {
            return "origin \(String(describing: registry.origin(of: added.id)))"
        }
        guard let pid = registry.devServer(of: added.id)?.pid else { return "no pid" }
        registry.stopAll(reason: .quit)
        guard !groupAlive(pid) else { return "quit left the server running" }
        guard registry.state(of: added.id) == .notStarted else { return "state after quit \(registry.state(of: added.id))" }
        let reloaded = LocalProjectStore.load(at: store).first { $0.id == added.id }
        return reloaded?.kind == .devServer && reloaded?.command?.hasPrefix("printf") == true
            ? nil : "the dev server did not round-trip: \(String(describing: reloaded))"
    }

    static func test_sheetRules() -> String? {
        var draft = project("", folder: URL(fileURLWithPath: "/tmp"))
        draft.command = nil
        let (noCommand, why) = DevOpsHubSettingsSheet.edited(draft, name: "api", folderText: "/tmp", portText: "",
                                                             opensWhenReady: true, startsAtLaunch: false,
                                                             requiresFolder: true, command: "", restartsOnCrash: true)
        guard noCommand == nil, why?.hasPrefix("Give the command") == true else { return "a missing command was accepted: \(String(describing: why))" }
        let (ok, problem) = DevOpsHubSettingsSheet.edited(draft, name: "api", folderText: "/tmp", portText: "",
                                                          opensWhenReady: true, startsAtLaunch: false, takenPorts: [0],
                                                          requiresFolder: true, command: "npm run dev", restartsOnCrash: false)
        guard let ok, ok.port == 0, ok.command == "npm run dev", !ok.restartsOnCrash else {
            return "an empty dev server port was refused: \(String(describing: problem))"
        }
        return nil
    }

    // MARK: FR5-S-03

    static func test_networkReach() -> String? {
        let reachable = ["  - Network:  http://0.0.0.0:3000", "ready - started server on 0.0.0.0:3000, url: http://localhost:3000",
                         "\u{1B}[32mListening on http://[::]:8080\u{1B}[0m", "serving on [::]:5000", "0.0.0.0:4000"]
        let loopback = ["  - Local:    http://localhost:3000", "http://127.0.0.1:5173/", "[::1]:4321", "10.0.0.0:3000",
                        "listening on 100.0.0.0:80", "version 0.0.0.0:1 is fine", "no address here"]
        for line in reachable where !DevServerRules.listensOnAllInterfaces(in: line) { return "missed \(line)" }
        // "version 0.0.0.0:1" has a one-digit port, so it is not an address.
        for line in loopback where DevServerRules.listensOnAllInterfaces(in: line) { return "flagged \(line)" }

        // Through a real process: the supervisor notices it, and the card says so.
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let wide = DevServerSupervisor(project: project("printf 'ready on http://0.0.0.0:4123/\\n'; sleep 30", folder: folder))
        let narrow = DevServerSupervisor(project: project("printf 'ready on http://127.0.0.1:4124/\\n'; sleep 30", folder: folder))
        defer { wide.stop(wait: true); narrow.stop(wait: true) }
        wide.start()
        narrow.start()
        guard pump(8, until: { wide.detectedPort != nil && narrow.detectedPort != nil }) else {
            return "the servers never printed an address (\(String(describing: wide.detectedPort)), \(String(describing: narrow.detectedPort)))"
        }
        guard wide.reachableFromNetwork, !narrow.reachableFromNetwork else {
            return "reachable: 0.0.0.0 \(wide.reachableFromNetwork), 127.0.0.1 \(narrow.reachableFromNetwork)"
        }
        let now = Date()
        let running = LocalProjectState.running(since: now)
        let card = DevOpsHubCardWords.make(project: wide.project, state: running, now: now, devPort: wide.detectedPort,
                                           devReachableFromNetwork: wide.reachableFromNetwork)
        guard card.status == "Reachable from your network \u{00B7} localhost:4123", card.tint == .warn,
              card.accessibilityLabel.contains("Reachable from your network") else {
            return "the card of a server on 0.0.0.0 does not say so: \(card)"
        }
        let quiet = DevOpsHubCardWords.make(project: narrow.project, state: running, now: now, devPort: narrow.detectedPort,
                                            devReachableFromNetwork: narrow.reachableFromNetwork)
        guard quiet.status?.hasPrefix("Running") == true, quiet.tint == .good else {
            return "a loopback server's card says it is reachable from the network"
        }
        // A stopped card never claims it.
        let stopped = DevOpsHubCardWords.make(project: wide.project, state: .notStarted, now: now,
                                              devReachableFromNetwork: true)
        return stopped.status == nil && stopped.detail?.contains("Reachable") == false
            ? nil : "a stopped card says it is reachable"
    }

    static func test_sheetCaptions() -> String? {
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // An existing dev server, and Add Project switched to Dev server.
        let edit = DevOpsHubSettingsSheet(project: project("npm run dev", folder: folder))
        _ = edit.view
        let add = DevOpsHubSettingsSheet.adding(port: 7425, takenPorts: [])
        _ = add.view
        guard add.debugPortCaption == DevOpsHubSettingsSheet.addPortCaption,
              add.debugPortCaption?.contains("Nothing on your network can reach it") == true else {
            return "fixture: Add Project's static caption is \(add.debugPortCaption ?? "nil")"
        }
        add.debugChooseKind(.devServer)
        for (name, sheet) in [("edit", edit), ("add", add)] {
            guard sheet.debugPortCaption == DevOpsHubSettingsSheet.devPortCaption else {
                return "\(name): the dev server's port caption is \(sheet.debugPortCaption ?? "nil")"
            }
            guard sheet.debugPortCaption?.contains("Nothing on your network") == false,
                  sheet.debugPortCaption?.contains("Grand Line does not restrict it") == true else {
                return "\(name): the port caption still promises the static server's protection"
            }
            guard sheet.debugCommandCaption?.contains("no sandbox") == true,
                  sheet.debugCommandCaption?.contains("Grand Line\u{2019}s environment") == true else {
                return "\(name): the command caption is \(sheet.debugCommandCaption ?? "nil")"
            }
            guard sheet.debugBrowserRowHidden else { return "\(name): Allow my browser is shown for a dev server" }
        }
        // Back to a static folder, the static captions return.
        add.debugChooseKind(.staticSite)
        guard add.debugPortCaption == DevOpsHubSettingsSheet.addPortCaption, !add.debugBrowserRowHidden else {
            return "a static folder lost its own caption or its browser switch"
        }
        return nil
    }

    static func test_launchConfirmation() -> String? {
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var asked: [HelmConfirm.Request] = []
        var answer = HelmConfirm.Response.cancel
        HelmConfirm.responderForTests = { request in asked.append(request); return answer }
        defer { HelmConfirm.responderForTests = nil }

        // The pure rule.
        var off = project("npm run dev", folder: folder)
        var on = off
        on.startsAtLaunch = true
        var changed = on
        changed.command = "npm run dev -- --host"
        var staticSite = on
        staticSite.kind = .staticSite
        guard DevOpsHubSettingsSheet.needsLaunchConfirmation(before: off, after: on),
              DevOpsHubSettingsSheet.needsLaunchConfirmation(before: nil, after: on),
              !DevOpsHubSettingsSheet.needsLaunchConfirmation(before: on, after: on),
              DevOpsHubSettingsSheet.needsLaunchConfirmation(before: on, after: changed),
              !DevOpsHubSettingsSheet.needsLaunchConfirmation(before: on, after: off),
              !DevOpsHubSettingsSheet.needsLaunchConfirmation(before: nil, after: staticSite) else {
            return "the rule for when to ask is wrong"
        }

        // Through the sheet: turning it on asks, with the command in the body.
        off.startsAtLaunch = false
        let sheet = DevOpsHubSettingsSheet(project: off)
        _ = sheet.view
        // Its port is found in its output (stored as 0), so the field is
        // empty, and Save does not refuse it as an invalid port.
        guard off.port == 0, sheet.debugPortText.isEmpty else {
            return "an existing dev server with no fixed port shows \(sheet.debugPortText) in the port field"
        }
        var saved: [LocalProject] = []
        sheet.onSave = { saved.append($0) }
        sheet.debugLaunchRow.isOn = true
        sheet.debugSave()
        guard asked.count == 1, asked[0].body.hasPrefix("npm run dev\n"), asked[0].body.contains("no sandbox") else {
            return "turning on Start when Grand Line opens asked \(asked.count) times: \(asked.map(\.body)), refused with \(sheet.lastProblem ?? "nothing"), port field \(sheet.debugPortText)"
        }
        guard saved.isEmpty, !sheet.debugLaunchRow.isOn else {
            return "a declined command was saved to run at launch (saved \(saved.count), switch \(sheet.debugLaunchRow.isOn))"
        }
        // Confirmed, it saves with the switch on.
        answer = .confirm
        sheet.debugLaunchRow.isOn = true
        sheet.debugSave()
        guard asked.count == 2, saved.count == 1, saved[0].startsAtLaunch else {
            return "a confirmed command was not saved to run at launch (asked \(asked.count), saved \(saved.count))"
        }
        // Saved again unchanged, it does not ask again.
        let again = DevOpsHubSettingsSheet(project: saved[0])
        _ = again.view
        again.onSave = { saved.append($0) }
        again.debugSave()
        guard asked.count == 2, saved.count == 2 else { return "an unchanged launch command was asked about again" }
        // A static folder that starts at launch runs no command, so no question.
        let site = DevOpsHubSettingsSheet.adding(port: 7426, takenPorts: [])
        _ = site.view
        site.debugSetName("docs")
        site.debugSetFields(folder: folder.path, port: "7426", opensWhenReady: true, startsAtLaunch: true)
        site.onSave = { saved.append($0) }
        site.debugSave()
        return asked.count == 2 && saved.count == 3 ? nil : "a static folder asked about a command (asked \(asked.count))"
    }

    // MARK: FR5-PF-04

    /// A server that ignores SIGTERM, and so does everything it starts (an
    /// ignored signal stays ignored across `exec`), so only the SIGKILL after
    /// the grace period stops it. It says "ready" once the trap is set: a
    /// login shell reads its profile first, and a SIGTERM that lands before
    /// the trap stops it at once.
    static let termIgnoringServer = "trap '' TERM; echo ready; while true; do sleep 0.2; done"

    static func test_quitWaitsOnce() -> String? {
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let registry = LocalProjectRegistry(storeURL: folder.appendingPathComponent("local-projects.json"))
        var ids: [String] = []
        for name in ["api", "web", "worker"] {
            var draft = project(termIgnoringServer, folder: folder)
            draft.name = name
            guard let added = registry.add(draft) else { return "the registry refused \(name)" }
            ids.append(added.id)
            registry.start(added.id)
        }
        guard pump(10, until: { ids.allSatisfy { registry.devServer(of: $0)?.log.lines.contains("ready") == true } }) else {
            return "the three servers never started: \(ids.map { registry.devServer(of: $0)?.log.lines ?? [] })"
        }
        let groups = ids.compactMap { registry.devServer(of: $0)?.pid }
        guard groups.count == 3, groups.allSatisfy(groupAlive) else { return "fixture: \(groups.count) groups running" }
        let started = Date()
        registry.stopAll(reason: .quit)
        let took = Date().timeIntervalSince(started)
        // SIGKILL is delivered at the end of the grace period; give the
        // kernel a moment to finish the processes off.
        _ = pump(2, until: { !groups.contains(where: groupAlive) })
        let survivors = groups.filter(groupAlive)
        if !survivors.isEmpty { survivors.forEach { killpg($0, SIGKILL) } }
        guard survivors.isEmpty else { return "quit left \(survivors.count) of the three groups running" }
        // Not vacuous: the servers really did hold out for the grace period.
        guard took >= DevServerRules.killGrace - 0.25 else {
            return "fixture: quit took \(took)s, so the servers did not ignore SIGTERM"
        }
        // One grace period for all three, not one each (9s before the fix).
        guard took < DevServerRules.killGrace + 1.5 else {
            return String(format: "quit took %.1fs for three slow servers, want one %.0fs grace period", took,
                          DevServerRules.killGrace)
        }
        return ids.allSatisfy({ registry.state(of: $0) == .notStarted }) ? nil : "a project still reads as running after quit"
    }

    // MARK: FR5-B-06

    /// A server that holds its port for 1.5 seconds after SIGTERM, the way a
    /// real one finishes its requests first. The port is a file in its
    /// folder, and a second copy started while it is held fails to bind.
    static let portHoldingServer = "if [ -e held ]; then echo 'Port 5173 is in use'; exit 1; fi; touch held; "
        + "trap '(trap \"\" TERM; sleep 1.5); rm -f held; exit 0' TERM; "
        + "printf 'Local: http://localhost:5173/\\n'; while true; do sleep 0.2; done"

    static func test_restartWaits() -> String? {
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let registry = LocalProjectRegistry(storeURL: folder.appendingPathComponent("local-projects.json"))
        guard let added = registry.add(project(portHoldingServer, folder: folder)) else { return "the registry refused the project" }
        let id = added.id
        defer { registry.stopAll(reason: .quit) }
        registry.start(id)
        guard pump(8, until: { registry.devServer(of: id)?.detectedPort != nil }),
              let first = registry.devServer(of: id)?.pid else {
            return "the first run never came up: \(registry.devServer(of: id)?.log.lines ?? [])"
        }
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("held").path) else {
            return "fixture: the server did not take its port"
        }
        registry.restart(id)
        guard pump(DevServerRules.killGrace + 8, until: {
            guard let server = registry.devServer(of: id), let pid = server.pid, pid != first else { return false }
            return server.detectedPort != nil
        }), let second = registry.devServer(of: id) else {
            return "the restarted server never came up: \(registry.devServer(of: id)?.log.lines ?? [])"
        }
        guard !groupAlive(first) else { return "the old server's group was still running when the new one started" }
        guard second.restarts == 0, !second.log.lines.contains("Port 5173 is in use") else {
            return "the restart raced the old server for its port: \(second.log.lines)"
        }
        // A Stop while a restart waits wins: nothing starts afterwards.
        registry.restart(id)
        registry.stop(id)
        _ = pump(DevServerRules.killGrace + 2) { false }
        return registry.devServer(of: id) == nil && !registry.state(of: id).isRunning
            ? nil : "a Stop during a restart's wait was overridden: \(registry.state(of: id))"
    }

    static func test_outputSplits() -> String? {
        // The decoder: a character and the marker, each cut across two reads.
        var decoder = DevServerOutputDecoder()
        let arrow = Array("\u{279C}".utf8)   // ➜, three bytes
        var text = decoder.feed([UInt8](" ".utf8) + arrow.prefix(1))
        text += decoder.feed(Array(arrow.dropFirst()) + Array(" Local\n".utf8))
        guard text == " \u{279C} Local\n" else { return "a character cut across two reads decoded as \(text.debugDescription)" }
        let marker = Array("\(DevServerRules.exitMarker)7\n".utf8)
        text = decoder.feed(Array("bye\n".utf8) + marker.prefix(10))
        text += decoder.feed(marker.dropFirst(10))
        text += decoder.flush()
        guard decoder.exitCode == 7 else { return "a marker cut across two reads lost the exit code" }
        guard text == "bye\n" else { return "the marker's text reached the log: \(text.debugDescription)" }

        // A real child that writes half a character, waits, then the rest.
        let folder = scratchFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let supervisor = DevServerSupervisor(project: project(
            "printf '\\342'; sleep 0.4; printf '\\236\\234 Local: http://localhost:5173/\\n'; sleep 60", folder: folder))
        supervisor.start()
        defer { supervisor.stop(wait: true) }
        guard pump(6, until: { supervisor.detectedPort != nil }) else { return "no address: \(supervisor.log.lines)" }
        guard supervisor.log.lines.contains("\u{279C} Local: http://localhost:5173/") else {
            return "the log garbled a character split across reads: \(supervisor.log.lines)"
        }
        return nil
    }
}

#endif
