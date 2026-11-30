// Grand Line - native macOS app.
//
// The review lab's verbs for the Tools page's Stack Lookout tab. Run them
// after `goto tools`; `render` then draws the window, with WebKit's own
// snapshot of the page composited in.
//
//     ux stacklookout checkout <path|none>   the checkout the tab loads (a path in the
//                                            tour file, never one committed here)
//     ux stacklookout node <path|auto>       the Node setting
//     ux stacklookout open                   open a Stack Lookout tab and wait for it to settle
//     ux stacklookout select <entry> [emulator]   select in the tab, as the page's dropdown would
//     ux stacklookout fixture badprofile     add a project whose profile is not valid YAML
//     ux stacklookout fixture schema99       add a project whose kept snapshot has schema 99
//     ux stacklookout fixture remote         add a project whose emulator is not on this Mac
//     ux stacklookout fixture local          add a valid project on this Mac that needs no Terraform
//                                            (each fixture is then selected, without a run)
//     ux stacklookout project <profile>      add a real profile by path and select it (no run)
//     ux stacklookout refresh                Refresh, and wait for the run to end
//     ux stacklookout dark|light             push a theme mode straight to the page
//     ux stacklookout settings <name>        render the settings sheet to <name>.png
//     ux stacklookout state                  log the tab's cover, status and selection
//
// The fixtures live in the tour's own directory, and the settings they change
// are this process's own (`AppDefaults.store` is a per-process suite here), so
// a tour never touches the captain's list. A real collector run is refused in
// a tour process by `ExternalToolGuard` when the checkout sits in the
// firstmate home, which is itself a real failure path worth rendering.
//
// GL-27: debug builds only.

#if FM_SELFTESTS

import AppKit

extension ReviewTourLab {

    static func applyStackLookoutUX(_ parts: [String], shell: WorkspaceShellController,
                                    outputDirectory: URL) -> String? {
        guard parts.first == "stacklookout" else { return nil }
        let rest = Array(parts.dropFirst())
        let settings = StackLookoutSettings.shared
        let tools = shell.workspace.tools
        func panel() -> StackLookoutPanel? { tools.debugCurrentTab?.stackLookout }
        func settle(_ seconds: TimeInterval = 15) {
            let deadline = Date().addingTimeInterval(seconds)
            while Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                guard let session = panel()?.session else { continue }
                if session.cover == .startingPage || session.page.pendingCallCount > 0 { continue }
                if case .collecting = session.cover { continue }
                if session.canCancel { continue }
                break
            }
            // Let the page paint what it was handed.
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            shell.view.layoutSubtreeIfNeeded()
        }
        func describe() -> String {
            guard let session = panel()?.session else { return "no Stack Lookout tab" }
            let selection = session.selection.map { "\($0.entryID)/\($0.snapshotID)" } ?? "-"
            return "cover \(session.cover), status \"\(session.status.text)\", selection \(selection), "
                + "\(session.entries.count) entries"
        }
        switch rest.first ?? "" {
        case "checkout":
            guard let path = rest.dropFirst().first else { return "ux stacklookout checkout FAILED - want a path" }
            settings.checkoutPath = path == "none" ? nil : path
            panel()?.checkCheckout()
            settle()
            return "ux stacklookout checkout \(path) (\(describe()))"
        case "node":
            guard let path = rest.dropFirst().first else { return "ux stacklookout node FAILED - want a path" }
            settings.nodePath = path == "auto" ? nil : path
            return "ux stacklookout node \(path)"
        case "open":
            tools.debugOpenTab(kind: .stackLookout)
            settle()
            return "ux stacklookout open (\(describe()))"
        case "select":
            guard let entry = rest.dropFirst().first, let session = panel()?.session else {
                return "ux stacklookout select FAILED - want an entry and an open tab"
            }
            session.select(entryID: entry, snapshotID: rest.dropFirst(2).first, runs: false)
            settle()
            return "ux stacklookout select (\(describe()))"
        case "project":
            guard let path = rest.dropFirst().first else { return "ux stacklookout project FAILED - want a profile path" }
            let url = URL(fileURLWithPath: path)
            switch StackLookoutProfile.load(url) {
            case .failure(let error):
                return "ux stacklookout project FAILED - \(error.message)"
            case .success(let profile):
                guard case .success(let project) = settings.add(profileURL: url, profile: profile) else {
                    return "ux stacklookout project FAILED - already listed"
                }
                settle(3)
                panel()?.session.select(entryID: StackLookoutEntry.projectEntryID(project.id), snapshotID: nil, runs: false)
                settle()
                return "ux stacklookout project (\(describe()))"
            }
        case "refresh":
            panel()?.session.refresh()
            settle(25)
            return "ux stacklookout refresh (\(describe()))"
        case "dark", "light":
            panel()?.session.themeChanged(dark: rest.first == "dark")
            settle(3)
            return "ux stacklookout \(rest[0])"
        case "fixture":
            let kind = rest.dropFirst().first ?? ""
            guard let (entryID, line) = addFixture(kind, settings: settings, in: outputDirectory) else {
                return "ux stacklookout fixture FAILED - unknown fixture \(kind)"
            }
            settle(3)
            panel()?.session.select(entryID: entryID, snapshotID: nil, runs: false)
            settle()
            return "ux stacklookout fixture \(kind): \(line)"
        case "settings":
            guard let name = rest.dropFirst().first else { return "ux stacklookout settings FAILED - want a name" }
            let sheet = StackLookoutSettingsSheet(settings: settings)
            let view = sheet.view
            let deadline = Date().addingTimeInterval(4)
            while Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
            view.layoutSubtreeIfNeeded()
            let url = outputDirectory.appendingPathComponent("\(name).png")
            // The size `sizeToFitContent` gave the sheet in `loadView`.
            let size = NSSize(width: HelmFormSheet.width, height: max(420, min(view.frame.height, 1000)))
            return renderFixed(view, size: size, to: url)
                ? "ux stacklookout settings -> \(url.path)" : "ux stacklookout settings FAILED"
        case "state":
            return "ux stacklookout state (\(describe()))"
        default:
            return "ux stacklookout FAILED - unknown verb \(rest.first ?? "")"
        }
    }

    /// Writes a fixture project under the tour's directory and adds it.
    private static func addFixture(_ kind: String, settings: StackLookoutSettings,
                                   in folder: URL) -> (entryID: String, line: String)? {
        let root = folder.appendingPathComponent("stack-lookout-fixtures/\(kind)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let profile = root.appendingPathComponent("lookout.profile.yaml")
        let name: String
        let text: String
        switch kind {
        case "badprofile":
            name = "Broken profile"
            text = "version: 1\nproject:\n  id: Not An Id\nemulators: []\nlayers: []\n"
        case "schema99", "remote", "local":
            name = ["remote": "Shared emulator", "local": "Payments stack"][kind] ?? "Future snapshot"
            let endpoint = kind == "remote" ? "http://emulator.internal.example:4566" : "http://127.0.0.1:4566"
            text = """
                version: 1
                project: { id: \(kind)-fixture, name: \(name) }
                emulators:
                  - { id: floci, kind: floci, label: Floci 2.6.0, endpoint: "\(endpoint)" }
                layers:
                  - { id: network, stateJson: network.state.json }

                """
        default:
            return nil
        }
        try? text.write(to: profile, atomically: true, encoding: .utf8)
        let project = StackLookoutProject(name: name, profilePath: profile.path)
        settings.replaceProjects(settings.projects + [project])
        if kind == "schema99" {
            let folder = StackLookoutCollector.snapshotsFolder()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let snapshot = #"{"schemaVersion": 99, "generatedAt": "2026-11-30T12:00:00Z"}"#
            try? snapshot.write(to: StackLookoutCollector.snapshotURL(projectID: project.id, emulatorID: "floci",
                                                                      in: folder),
                                atomically: true, encoding: .utf8)
        }
        let entryID = StackLookoutEntry.projectEntryID(project.id)
        return (entryID, "\(entryID) at \(profile.path)")
    }
}

#endif
