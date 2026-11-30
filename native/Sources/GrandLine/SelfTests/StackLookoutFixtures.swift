// Grand Line - native macOS app.
//
// A small fake Stack Lookout checkout for the Stack Lookout suites, written
// into a scratch folder at run time. Nothing in it comes from the Stack
// Lookout repository, which is private: the page is a few lines that speak
// the same bridge (`docs/design.md`, "The bridge"), and the snapshots are
// minimal objects with the fields the page's own check reads.
//
// The page records what the host did to it, so a suite can read it back
// through `window.FakeLookout`: the theme it was given, whether its theme
// button is hidden, the projects in its dropdown, the snapshot it shows, and
// how many times it was suspended.
//
// GL-27: debug builds only.

#if FM_SELFTESTS

import Foundation

enum StackLookoutFixtures {

    /// The CSP Stack Lookout's own page carries.
    static let strictPolicy = "default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; "
        + "font-src 'self'; connect-src 'self'; object-src 'none'; base-uri 'none'; form-action 'none'"

    static func indexHTML(policy: String? = strictPolicy) -> String {
        let meta = policy.map { "<meta http-equiv=\"Content-Security-Policy\"\n      content=\"\($0)\" />" } ?? ""
        return """
            <!doctype html>
            <html lang="en">
              <head>
                <meta charset="utf-8" />
                \(meta)
                <link rel="stylesheet" href="./app.css" />
              </head>
              <body>
                <select id="project-select"></select>
                <h1 id="title">waiting</h1>
                <button id="theme-btn" type="button">Theme</button>
                <script src="./app.js"></script>
              </body>
            </html>
            """
    }

    /// The fake page's script: the bridge, and a record of what it was told.
    static let appJS = """
        (function () {
          var state = { theme: 'system', ownsTheme: false, projects: [], projectId: null, snapshotId: null,
                        suspends: 0, resumes: 0 };
          window.FakeLookout = state;
          function post(m) { window.webkit.messageHandlers.stackLookout.postMessage(m); }
          function answer(id, fn) {
            try { var extra = fn() || {}; extra.type = 'reply'; extra.callID = id; extra.ok = true; post(extra); }
            catch (e) { post({ type: 'reply', callID: id, ok: false, message: String(e.message || e) }); }
          }
          var select = document.getElementById('project-select');
          select.addEventListener('change', function () {
            var wanted = select.value;
            select.value = state.projectId || '';
            post({ type: 'request', action: 'selectProject', projectId: wanted });
          });
          window.StackLookout = {
            setProjects: function (id, p) { answer(id, function () {
              state.projects = p.projects;
              select.innerHTML = '';
              p.projects.forEach(function (x) {
                var o = document.createElement('option'); o.value = x.id; o.textContent = x.name; select.appendChild(o);
              });
              select.value = state.projectId || '';
            }); },
            show: function (id, p) { answer(id, function () {
              if (p.snapshot.schemaVersion !== 1) { throw new Error('This page reads schema version 1.'); }
              state.projectId = p.projectId; state.snapshotId = p.snapshotId;
              select.value = p.projectId;
              document.getElementById('title').textContent = p.snapshot.project.name;
            }); },
            setTheme: function (id, p) { answer(id, function () {
              state.theme = p.theme; document.documentElement.setAttribute('data-theme', p.theme);
            }); },
            configure: function (id, p) { answer(id, function () {
              state.ownsTheme = !!p.ownsTheme; document.getElementById('theme-btn').hidden = !!p.ownsTheme;
            }); },
            suspend: function (id) { answer(id, function () { state.suspends += 1; }); },
            resume: function (id) { answer(id, function () { state.resumes += 1; }); },
            getState: function (id) { answer(id, function () {
              return { projectId: state.projectId, snapshotId: state.snapshotId };
            }); }
          };
          post({ type: 'ready', bridgeVersion: BRIDGE_VERSION, schemaVersions: [1] });
        })();
        """

    static func snapshot(projectID: String, name: String, schemaVersion: Int = 1) -> String {
        """
        {"schemaVersion": \(schemaVersion), "generatedAt": "2026-11-30T12:00:00Z",
         "project": {"id": "\(projectID)", "name": "\(name)"},
         "emulator": {"kind": "floci", "label": "Floci 2.6.0"},
         "layers": [], "resources": [], "relations": [], "reads": [], "gaps": [], "warnings": [],
         "overlay": {"nodes": [], "edges": []}, "layout": {}}
        """
    }

    struct Options {
        var name = "stack-lookout"
        var version = "0.1.0"
        var builtVersion: String? = "0.1.0"
        var policy: String? = StackLookoutFixtures.strictPolicy
        var bridgeVersion = 1
        var pageBuilt = true
        var collectorBuilt = true
        var samples = true
    }

    /// A fresh fake checkout. The caller removes it.
    static func makeCheckout(_ options: Options = Options()) throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("stack-lookout-fixture-\(UUID().uuidString)",
                                                                isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try #"{"name": "\#(options.name)", "version": "\#(options.version)", "private": true}"#
            .write(to: root.appendingPathComponent("package.json"), atomically: true, encoding: .utf8)
        if options.pageBuilt {
            let ui = root.appendingPathComponent("dist/ui", isDirectory: true)
            try fm.createDirectory(at: ui, withIntermediateDirectories: true)
            try indexHTML(policy: options.policy).write(to: ui.appendingPathComponent("index.html"),
                                                        atomically: true, encoding: .utf8)
            try appJS.replacingOccurrences(of: "BRIDGE_VERSION", with: "\(options.bridgeVersion)")
                .write(to: ui.appendingPathComponent("app.js"), atomically: true, encoding: .utf8)
            try "body { font-family: system-ui; }".write(to: ui.appendingPathComponent("app.css"),
                                                         atomically: true, encoding: .utf8)
            let info = options.builtVersion.map { "stack-lookout \($0)\nesbuild 0.28.2\n" } ?? "esbuild 0.28.2\n"
            try info.write(to: ui.appendingPathComponent("BUILD-INFO.txt"), atomically: true, encoding: .utf8)
        }
        if options.collectorBuilt {
            let collector = root.appendingPathComponent(StackLookoutCheckout.collectorPath)
            try fm.createDirectory(at: collector.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "// fake collector, never run\n".write(to: collector, atomically: true, encoding: .utf8)
        }
        if options.samples {
            let folder = root.appendingPathComponent("examples/snapshots", isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try snapshot(projectID: "alpha", name: "Alpha stack")
                .write(to: folder.appendingPathComponent("alpha.floci.json"), atomically: true, encoding: .utf8)
            try snapshot(projectID: "alpha", name: "Alpha stack on moto")
                .write(to: folder.appendingPathComponent("alpha.moto.json"), atomically: true, encoding: .utf8)
            try snapshot(projectID: "beta", name: "Beta pipeline")
                .write(to: folder.appendingPathComponent("beta.floci.json"), atomically: true, encoding: .utf8)
            try snapshot(projectID: "outside", name: "Outside")
                .write(to: root.appendingPathComponent("examples/outside.json"), atomically: true, encoding: .utf8)
            let catalog = """
                {"projects": [
                  {"id": "alpha", "name": "Alpha stack", "snapshots": [
                    {"id": "floci", "label": "Floci 2.6.0", "file": "alpha.floci.json"},
                    {"id": "moto", "label": "moto 5.2.6", "file": "alpha.moto.json"},
                    {"id": "escape", "label": "Escape", "file": "../outside.json"},
                    {"id": "gone", "label": "Gone", "file": "missing.json"}]},
                  {"id": "beta", "name": "Beta pipeline", "snapshots": [
                    {"id": "floci", "label": "Floci 2.6.0", "file": "beta.floci.json"}]},
                  {"id": "Bad Id", "name": "Refused", "snapshots": [
                    {"id": "floci", "label": "Floci", "file": "beta.floci.json"}]}
                ]}
                """
            try catalog.write(to: folder.appendingPathComponent("catalog.json"), atomically: true, encoding: .utf8)
        }
        return root
    }

    /// A profile file in a scratch folder, for a project entry.
    static func makeProfile(_ text: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("stack-lookout-profile-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("lookout.profile.yaml")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// A valid profile on this Mac that needs no Terraform.
    static func localProfile(id: String = "payments", endpoint: String = "http://127.0.0.1:4566",
                             terraformLayer: Bool = false, binary: String? = nil) -> String {
        let layer = terraformLayer ? "  - { id: network, root: terraform/network }"
                                   : "  - { id: network, stateJson: network.state.json }"
        let terraform = binary.map { "terraform:\n  binary: \"\($0)\"\n" } ?? ""
        return """
            # yaml-language-server: $schema=../../schema/profile.v1.schema.json
            version: 1
            project:
              id: \(id)
              name: Payments stack
              description: >-
                A folded description that
                spans two lines.
            emulators:
              - id: floci
                kind: floci
                label: Floci 2.6.0
                endpoint: "\(endpoint)"
              - { id: moto, kind: moto, label: moto 5.2.6, endpointFromEnv: MOTO_ENDPOINT }
            \(terraform)layers:
            \(layer)
            applyOrder:
              - [network]

            """
    }

    /// This process's own preference domain (a per-process suite in any
    /// `FM_RUN_*` process, swept at exit), with every Stack Lookout key
    /// cleared, so each case starts from nothing and nothing reaches the
    /// captain's real domain.
    static func cleanDefaults() -> UserDefaults {
        let store = AppDefaults.store
        precondition(AppDefaults.testSuiteName != nil, "a Stack Lookout suite must run in its own preference domain")
        for key in store.dictionaryRepresentation().keys where key.hasPrefix("fm.stackLookout.") {
            store.removeObject(forKey: key)
        }
        return store
    }
}

#endif
