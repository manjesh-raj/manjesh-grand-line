// Grand Line - native macOS app.
//
// Stack Lookout's local checkout: where the Tools page's Stack Lookout tab
// finds the page it shows, the collector it runs and the samples it lists.
//
// ## Why a checkout, not a vendored bundle
//
// Stack Lookout is a separate, private project, and this repository is
// public. The captain chose to keep it private, so nothing from it is
// committed here: no page bundle, no collector, no samples. The tab loads all
// three at runtime from a checkout the captain points to in the tab's own
// settings sheet, built with Stack Lookout's own `npm run build`.
//
// That changes what "trusted" means compared with Excalidraw or Monaco. Those
// bundles are committed and reviewed, so their CSP is a fact about this
// repository. A checkout is whatever is on disk today, so it is checked before
// anything in it is loaded or run, and the checks below are the whole of what
// Grand Line assumes about it:
//
// - it is Stack Lookout (`package.json` names it),
// - its page is built (`dist/ui` holds the four files `npm run build` writes),
// - the build is current (`dist/ui/BUILD-INFO.txt` names the same version as
//   `package.json`, so a checkout pulled forward without a rebuild is caught),
// - and the page's own Content-Security-Policy allows no network at all.
//
// The page then has to answer the bridge's `ready` with a bridge version this
// app speaks (`StackLookoutBridge`), and `StackLookoutWebView` blocks every
// request that is not a local file with a content rule list, whatever the
// page's own policy says. So the CSP check is the first of two locks, not the
// only one.
//
// The collector is optional at this stage. A checkout whose page is built but
// whose collector is not still shows the samples; a real project then says
// the collector is missing when it is selected.
//
// Pure file reads, no AppKit, so `StackLookoutSelfTest` checks every state
// against a small fake checkout in a scratch folder.

import Foundation

/// A checkout that passed every check below.
struct StackLookoutCheckout: Equatable {
    /// The checkout's folder, symlinks resolved.
    let root: URL
    /// `dist/ui`, symlinks resolved. The web view's read access and its
    /// navigation policy are both scoped to exactly this folder.
    let uiDirectory: URL
    let indexURL: URL
    /// `dist/collector/stack-lookout.mjs`, or nil when only the page is built.
    let collectorURL: URL?
    /// `package.json`'s version, which `dist/ui/BUILD-INFO.txt` also names.
    let version: String
    /// The samples the checkout carries, in its catalog's order. Empty when
    /// the checkout has no `examples/snapshots/catalog.json`.
    let samples: [StackLookoutSample]

    /// What Stack Lookout's README says to run, shown by the first-run state.
    static let buildCommands = ["npm ci", "npm run build"]
    /// The page files `npm run build` writes into `dist/ui`.
    static let pageFiles = ["index.html", "app.js", "app.css", "BUILD-INFO.txt"]
    static let collectorPath = "dist/collector/stack-lookout.mjs"
    static let catalogPath = "examples/snapshots/catalog.json"
}

/// One sample project from the checkout's `examples/snapshots/catalog.json`.
struct StackLookoutSample: Equatable {
    struct Snapshot: Equatable {
        let id: String
        let label: String
        let file: URL
    }
    let id: String
    let name: String
    let snapshots: [Snapshot]
}

enum StackLookoutCheckoutStatus: Equatable {
    /// No folder is set yet: the first-run state.
    case notSet
    /// The folder that was set is gone.
    case missing(path: String)
    /// The folder is not a Stack Lookout checkout.
    case notStackLookout(path: String, reason: String)
    /// Stack Lookout, but its page is not built.
    case notBuilt(path: String, missing: [String])
    /// The page was built from another version than the one checked out.
    case stale(path: String, built: String, checkedOut: String)
    /// The page's own Content-Security-Policy would let it reach the network.
    case unsafePage(path: String, reason: String)
    case ready(StackLookoutCheckout)

    var checkout: StackLookoutCheckout? {
        if case .ready(let checkout) = self { return checkout }
        return nil
    }
}

enum StackLookoutCheckoutCheck {

    /// Checks the folder at `path` (a `~` is expanded). Reads files, so call it
    /// off the main thread in the app.
    static func check(path: String?, fileManager: FileManager = .default) -> StackLookoutCheckoutStatus {
        let trimmed = (path ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .notSet }
        let expanded = (trimmed as NSString).expandingTildeInPath
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: expanded, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .missing(path: trimmed)
        }
        let root = URL(fileURLWithPath: realPath(expanded), isDirectory: true)

        let packageURL = root.appendingPathComponent("package.json")
        guard let packageData = try? Data(contentsOf: packageURL),
              let package = try? JSONSerialization.jsonObject(with: packageData) as? [String: Any] else {
            return .notStackLookout(path: trimmed, reason: "It has no readable package.json.")
        }
        guard (package["name"] as? String) == "stack-lookout" else {
            let name = (package["name"] as? String).map { "\u{201C}\($0)\u{201D}" } ?? "no name"
            return .notStackLookout(path: trimmed, reason: "Its package.json names \(name), not stack-lookout.")
        }
        guard let version = package["version"] as? String, isVersion(version) else {
            return .notStackLookout(path: trimmed, reason: "Its package.json has no version.")
        }

        let ui = root.appendingPathComponent("dist/ui", isDirectory: true)
        let missing = StackLookoutCheckout.pageFiles.filter {
            !fileManager.fileExists(atPath: ui.appendingPathComponent($0).path)
        }
        guard missing.isEmpty else {
            return .notBuilt(path: trimmed, missing: missing.map { "dist/ui/\($0)" })
        }
        let uiDirectory = URL(fileURLWithPath: realPath(ui.path), isDirectory: true)

        let buildInfo = (try? String(contentsOf: uiDirectory.appendingPathComponent("BUILD-INFO.txt"), encoding: .utf8)) ?? ""
        guard let built = builtVersion(fromBuildInfo: buildInfo) else {
            return .notBuilt(path: trimmed, missing: ["a version in dist/ui/BUILD-INFO.txt"])
        }
        guard built == version else {
            return .stale(path: trimmed, built: built, checkedOut: version)
        }

        let indexURL = uiDirectory.appendingPathComponent("index.html")
        let html = (try? String(contentsOf: indexURL, encoding: .utf8)) ?? ""
        if let problem = cspProblem(inPage: html) {
            return .unsafePage(path: trimmed, reason: problem)
        }

        let collector = root.appendingPathComponent(StackLookoutCheckout.collectorPath)
        return .ready(StackLookoutCheckout(
            root: root,
            uiDirectory: uiDirectory,
            indexURL: indexURL,
            collectorURL: fileManager.fileExists(atPath: collector.path) ? collector : nil,
            version: version,
            samples: samples(in: root, fileManager: fileManager)))
    }

    /// `realpath(3)`, because `resolvingSymlinksInPath` does not resolve a
    /// `/var/folders` temporary path (AGENTS.md, "Stores, subprocesses and
    /// secrets"), and the navigation policy compares resolved components.
    static func realPath(_ path: String) -> String {
        guard let resolved = Darwin.realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// `1.2.3`, with an optional pre-release or build suffix.
    static func isVersion(_ text: String) -> Bool {
        text.range(of: #"^\d+\.\d+\.\d+([-+][0-9A-Za-z.-]+)?$"#, options: .regularExpression) != nil
    }

    /// The version on `BUILD-INFO.txt`'s `stack-lookout <version>` line.
    static func builtVersion(fromBuildInfo text: String) -> String? {
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ")
            if parts.count == 2, parts[0] == "stack-lookout", isVersion(String(parts[1])) {
                return String(parts[1])
            }
        }
        return nil
    }

    // MARK: The page's own policy

    /// The only sources a directive may name. Everything else - a scheme
    /// (`https:`), a host, a wildcard, an `unsafe-*` keyword - is refused,
    /// because the page needs none of it and each is a way out.
    private static let allowedSources: Set<String> = ["'self'", "'none'", "data:"]

    /// Why the page's Content-Security-Policy is not strict enough, or nil
    /// when it is. It must exist, name `default-src` and `connect-src`, and
    /// allow nothing beyond the page's own files (and `data:` images).
    static func cspProblem(inPage html: String) -> String? {
        guard let policy = contentSecurityPolicy(inPage: html) else {
            return "Its dist/ui/index.html has no Content-Security-Policy."
        }
        var directives: [String: [String]] = [:]
        for part in policy.split(separator: ";") {
            let tokens = part.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)
            guard let name = tokens.first?.lowercased() else { continue }
            directives[name] = Array(tokens.dropFirst())
        }
        for required in ["default-src", "connect-src"] where directives[required] == nil {
            return "Its page policy does not set \(required)."
        }
        for (name, sources) in directives.sorted(by: { $0.key < $1.key }) {
            if let source = sources.first(where: { !allowedSources.contains($0.lowercased()) }) {
                return "Its page policy lets \(name) reach \(source)."
            }
        }
        return nil
    }

    /// The `content` of the page's `<meta http-equiv="Content-Security-Policy">`.
    static func contentSecurityPolicy(inPage html: String) -> String? {
        let metaPattern = #"<meta\b[^>]*http-equiv\s*=\s*["']Content-Security-Policy["'][^>]*>"#
        guard let meta = html.range(of: metaPattern, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        let tag = String(html[meta])
        for quote in ["\"", "'"] {
            let pattern = "content\\s*=\\s*\(quote)([^\(quote)]*)\(quote)"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)),
                  let range = Range(match.range(at: 1), in: tag) else { continue }
            return String(tag[range])
        }
        return nil
    }

    // MARK: Samples

    /// The same rule the profile schema gives project ids.
    static func isID(_ text: String) -> Bool {
        text.count <= 64 && text.range(of: #"^[a-z0-9][a-z0-9._-]*$"#, options: .regularExpression) != nil
    }

    /// The checkout's samples. An entry that names anything but a plain
    /// `.json` file in the snapshots folder is skipped, so a catalog cannot
    /// point the tab at a file outside it.
    static func samples(in root: URL, fileManager: FileManager = .default) -> [StackLookoutSample] {
        let catalogURL = root.appendingPathComponent(StackLookoutCheckout.catalogPath)
        guard let data = try? Data(contentsOf: catalogURL),
              let catalog = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let projects = catalog["projects"] as? [[String: Any]] else { return [] }
        let folder = catalogURL.deletingLastPathComponent()
        var result: [StackLookoutSample] = []
        for project in projects {
            guard let id = project["id"] as? String, isID(id),
                  let name = project["name"] as? String, !name.isEmpty,
                  let entries = project["snapshots"] as? [[String: Any]] else { continue }
            let snapshots: [StackLookoutSample.Snapshot] = entries.compactMap { entry in
                guard let snapshotID = entry["id"] as? String, isID(snapshotID),
                      let file = entry["file"] as? String,
                      file.range(of: #"^[A-Za-z0-9._-]+\.json$"#, options: .regularExpression) != nil,
                      !file.hasPrefix(".") else { return nil }
                let url = folder.appendingPathComponent(file)
                guard fileManager.fileExists(atPath: url.path) else { return nil }
                let label = (entry["label"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? snapshotID
                return .init(id: snapshotID, label: label, file: url)
            }
            guard !snapshots.isEmpty, !result.contains(where: { $0.id == id }) else { continue }
            result.append(StackLookoutSample(id: id, name: name, snapshots: snapshots))
        }
        return result
    }
}
