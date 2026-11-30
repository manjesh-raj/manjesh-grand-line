// Grand Line - native macOS app.
//
// A Stack Lookout project profile (`lookout.profile.yaml`), read far enough to
// do three things the collector cannot do for Grand Line:
//
// - refuse a file that is not a profile when it is added, with a reason,
//   rather than at the first collection,
// - list the profile's emulators, which become the page's emulator dropdown
//   for that project,
// - and decide, before anything runs, whether an emulator's endpoint is on
//   this Mac.
//
// The collector validates the whole file against its JSON schema every time
// it runs, so this is deliberately the structural subset Grand Line needs,
// not a second copy of that schema. The rules it does check are the schema's
// own (`schema/profile.v1.schema.json` in the Stack Lookout repository).
//
// ## "On this Mac"
//
// The same rule the collector applies (`isLoopbackHost` in its
// `src/collector/safety.ts`): `localhost`, `*.localhost`, `127.0.0.0/8` and
// `::1`, decided from the text alone, never by resolving a name. A name that
// resolves to 127.0.0.1 today can resolve elsewhere tomorrow.
//
// Pure, so `StackLookoutSelfTest` covers it without a file on disk.

import Foundation
import Yaml

struct StackLookoutProfile: Equatable {

    struct Emulator: Equatable {
        let id: String
        let kind: String
        let label: String
        let endpoint: String?
        let endpointFromEnv: String?
        let region: String
    }

    let file: URL
    let projectID: String
    let name: String
    let summary: String?
    let emulators: [Emulator]
    let layerCount: Int
    /// True when at least one layer is a Terraform root rather than saved
    /// JSON, so a run needs Terraform (or OpenTofu) to be installed.
    let needsTerraform: Bool
    /// The profile's `terraform.binary`, or `terraform`.
    let terraformBinary: String

    static let emulatorKinds: Set<String> = ["floci", "moto", "aws-emulator", "aws", "other"]

    /// Reads and checks the profile at `url`. The error's text is what the
    /// tab shows.
    static func load(_ url: URL) -> Result<StackLookoutProfile, StackLookoutProfileError> {
        guard let data = try? Data(contentsOf: url) else {
            return .failure(.init("Grand Line could not read \(url.lastPathComponent)."))
        }
        guard let text = String(data: data, encoding: .utf8) else {
            return .failure(.init("\(url.lastPathComponent) is not a text file."))
        }
        return parse(text, file: url)
    }

    static func parse(_ text: String, file: URL) -> Result<StackLookoutProfile, StackLookoutProfileError> {
        let name = file.lastPathComponent
        let doc: Yaml
        do {
            doc = try Yaml.load(text)
        } catch {
            return .failure(.init("\(name) is not valid YAML."))
        }
        guard doc.dictionary != nil else {
            return .failure(.init("\(name) is not a Stack Lookout profile: it is not a YAML mapping."))
        }
        var problems: [String] = []

        if doc["version"].int != 1 {
            problems.append("version must be 1")
        }

        let project = doc["project"]
        let projectID = project["id"].string ?? ""
        if !StackLookoutCheckoutCheck.isID(projectID) {
            problems.append("project.id must be lower-case letters, digits, dots, dashes or underscores")
        }
        let projectName = (project["name"].string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if projectName.isEmpty { problems.append("project.name is missing") }

        var emulators: [Emulator] = []
        let emulatorList = doc["emulators"].array ?? []
        if emulatorList.isEmpty { problems.append("emulators must list at least one emulator") }
        for (index, entry) in emulatorList.enumerated() {
            let id = entry["id"].string ?? ""
            let kind = entry["kind"].string ?? ""
            guard StackLookoutCheckoutCheck.isID(id) else {
                problems.append("emulators[\(index)].id is missing or not an id")
                continue
            }
            guard emulatorKinds.contains(kind) else {
                problems.append("emulator \"\(id)\" has kind \"\(kind)\", which is not one of "
                                + emulatorKinds.sorted().joined(separator: ", "))
                continue
            }
            guard !emulators.contains(where: { $0.id == id }) else {
                problems.append("emulator \"\(id)\" is listed twice")
                continue
            }
            let fromEnv = entry["endpointFromEnv"].string
            if let fromEnv, fromEnv.range(of: #"^[A-Z_][A-Z0-9_]*$"#, options: .regularExpression) == nil {
                problems.append("emulator \"\(id)\"'s endpointFromEnv is not a variable name")
                continue
            }
            let label = (entry["label"].string ?? "").trimmingCharacters(in: .whitespaces)
            emulators.append(Emulator(id: id, kind: kind, label: label.isEmpty ? id : label,
                                      endpoint: entry["endpoint"].string, endpointFromEnv: fromEnv,
                                      region: entry["region"].string ?? "us-east-1"))
        }

        let layers = doc["layers"].array ?? []
        if layers.isEmpty { problems.append("layers must list at least one layer") }
        var needsTerraform = false
        for (index, layer) in layers.enumerated() {
            let hasRoot = layer["root"].string != nil
            let hasState = layer["stateJson"].string != nil
            if !StackLookoutCheckoutCheck.isID(layer["id"].string ?? "") {
                problems.append("layers[\(index)].id is missing or not an id")
            }
            if !hasRoot && !hasState {
                problems.append("layers[\(index)] needs a root or a stateJson")
            }
            if hasRoot && !hasState { needsTerraform = true }
        }

        guard problems.isEmpty else {
            let shown = problems.prefix(5).map { "\u{2022} \($0)" }.joined(separator: "\n")
            let more = problems.count > 5 ? "\n\u{2022} and \(problems.count - 5) more" : ""
            return .failure(.init("\(name) is not a valid Stack Lookout profile:\n\(shown)\(more)"))
        }
        let binary = (doc["terraform"]["binary"].string ?? "").trimmingCharacters(in: .whitespaces)
        return .success(StackLookoutProfile(
            file: file,
            projectID: projectID,
            name: projectName,
            summary: project["description"].string,
            emulators: emulators,
            layerCount: layers.count,
            needsTerraform: needsTerraform,
            terraformBinary: binary.isEmpty ? "terraform" : binary))
    }
}

struct StackLookoutProfileError: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
}

// MARK: - Endpoints

/// Where one emulator's reads would go.
enum StackLookoutEndpoint: Equatable {
    /// On this Mac.
    case local(url: String)
    /// Somewhere else. Refused unless the project allows it, and then only
    /// after a warning.
    case remote(host: String, url: String)
    /// The profile names no endpoint, which means the AWS SDK's own: real AWS.
    case realAWS
    /// The profile reads the endpoint from a variable Grand Line does not have.
    case unsetVariable(String)
    case invalid(String)

    /// Classifies `emulator`'s endpoint. `environment` is Grand Line's own,
    /// which is where an `endpointFromEnv` variable would have to come from:
    /// a Mac app does not inherit a shell's variables, and the collector
    /// runs with a scrubbed environment, so Grand Line resolves the variable
    /// itself and passes the value as `--endpoint`.
    static func of(_ emulator: StackLookoutProfile.Emulator,
                   environment: [String: String] = ProcessInfo.processInfo.environment) -> StackLookoutEndpoint {
        if let endpoint = emulator.endpoint, !endpoint.isEmpty { return classify(endpoint) }
        if let variable = emulator.endpointFromEnv {
            guard let value = environment[variable], !value.isEmpty else { return .unsetVariable(variable) }
            return classify(value)
        }
        return .realAWS
    }

    static func classify(_ text: String) -> StackLookoutEndpoint {
        guard let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, !host.isEmpty else {
            return .invalid("The endpoint \u{201C}\(text)\u{201D} is not a URL.")
        }
        guard scheme == "http" || scheme == "https" else {
            return .invalid("The endpoint \u{201C}\(text)\u{201D} must use http or https.")
        }
        guard components.user == nil, components.password == nil else {
            return .invalid("The endpoint must not carry a user name or password.")
        }
        return isLoopbackHost(host) ? .local(url: text) : .remote(host: host, url: text)
    }

    /// The collector's own rule, from the text alone.
    static func isLoopbackHost(_ hostname: String) -> Bool {
        var host = hostname.lowercased()
        if host.hasPrefix("[") && host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host == "localhost" || host.hasSuffix(".localhost") { return true }
        if host == "::1" || host == "0:0:0:0:0:0:0:1" { return true }
        let octets = host.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4, octets[0] == "127" else { return false }
        return octets.allSatisfy { octet in
            octet.count >= 1 && octet.count <= 3 && octet.allSatisfy(\.isNumber) && (Int(octet) ?? 256) <= 255
        }
    }
}
