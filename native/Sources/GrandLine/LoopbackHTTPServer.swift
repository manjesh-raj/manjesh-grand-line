// Grand Line - native macOS app.
//
// A minimal HTTP/1.1 server on `127.0.0.1`, for the app lock's Google
// sign-in redirect (`fm/grandline-google-signin-lock`, see
// `GoogleSignInFlow.swift`).
//
// It listens on a port the system picks, only on the loopback interface, so
// nothing off this Mac can connect. Each connection carries one request,
// gets one response, and is closed. A request over 64 KB, or one that sends
// nothing for ten seconds (a browser's speculative pre-connection does
// that), is dropped. That is all the redirect needs, and all a suite's fake
// OAuth server needs, which is the second user of this type.
//
// It runs on its own serial queue. `handler` is called there, and answers
// through its reply closure from any thread, once, so the sign-in can hold
// the browser's page open while it verifies the sign-in and then say what
// actually happened.

import Foundation
import Network

/// One request the server read.
struct LoopbackHTTPRequest: Sendable {
    let method: String
    /// The request target, such as `/?state=...&code=...`.
    let target: String
    /// Header names lowercased.
    let headers: [String: String]
    let body: Data

    var path: String { URLComponents(string: target)?.path ?? target }

    /// The form fields of a `POST` body.
    var formFields: [String: String] {
        var components = URLComponents()
        components.percentEncodedQuery = String(decoding: body, as: UTF8.self)
            .replacingOccurrences(of: "+", with: "%20")
        var fields: [String: String] = [:]
        for item in components.queryItems ?? [] { fields[item.name] = item.value ?? "" }
        return fields
    }
}

/// One response.
struct LoopbackHTTPResponse: Sendable {
    var status: Int
    var contentType: String
    var body: Data
    var extraHeaders: [String: String] = [:]

    static func html(_ status: Int, _ html: String) -> LoopbackHTTPResponse {
        LoopbackHTTPResponse(status: status, contentType: "text/html; charset=utf-8", body: Data(html.utf8))
    }

    static func json(_ status: Int, _ data: Data) -> LoopbackHTTPResponse {
        LoopbackHTTPResponse(status: status, contentType: "application/json", body: data)
    }

    static func redirect(to location: String) -> LoopbackHTTPResponse {
        LoopbackHTTPResponse(status: 302, contentType: "text/plain", body: Data(), extraHeaders: ["Location": location])
    }

    static let notFound = LoopbackHTTPResponse(status: 404, contentType: "text/plain", body: Data("Not found".utf8))

    /// The bytes on the wire. `no-store`, so a browser never caches a page
    /// that carried a one-time code.
    var serialized: Data {
        let reasons = [200: "OK", 302: "Found", 400: "Bad Request", 401: "Unauthorized",
                       404: "Not Found", 413: "Payload Too Large", 500: "Internal Server Error"]
        var head = "HTTP/1.1 \(status) \(reasons[status] ?? "Status")\r\n"
        head += "Content-Type: \(contentType)\r\nContent-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\nConnection: close\r\n"
        for (name, value) in extraHeaders.sorted(by: { $0.key < $1.key }) { head += "\(name): \(value)\r\n" }
        return Data((head + "\r\n").utf8) + body
    }
}

final class LoopbackHTTPServer: @unchecked Sendable {

    /// Called on the server's queue for each request; `reply` may be called
    /// from any thread, and only its first call counts.
    typealias Handler = @Sendable (LoopbackHTTPRequest, @escaping @Sendable (LoopbackHTTPResponse) -> Void) -> Void

    static let maximumRequestBytes = 64 * 1024
    static let idleTimeout: TimeInterval = 10

    private let queue = DispatchQueue(label: "com.manjesh.grandline.loopback-http")
    private let handler: Handler
    /// Only touched on `queue`.
    nonisolated(unsafe) private var listener: NWListener?
    nonisolated(unsafe) private var connections: [ObjectIdentifier: NWConnection] = [:]
    nonisolated(unsafe) private var stopped = false

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    /// Starts listening on `127.0.0.1` at a port the system picks. `ready`
    /// runs once, on the server's queue, with the port, or `nil` when the
    /// listener could not start.
    func start(ready: @escaping @Sendable (UInt16?) -> Void) {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        parameters.acceptLocalOnly = true
        parameters.allowLocalEndpointReuse = false
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            AppLog.network.error("loopback listener could not be created: \(error.localizedDescription, privacy: .public)")
            queue.async { ready(nil) }
            return
        }
        queue.async { [self] in
            guard !stopped else { ready(nil); return }
            self.listener = listener
            let once = OnceFlag()
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    if once.claim() { ready(listener.port?.rawValue) }
                case .failed(let error):
                    AppLog.network.error("loopback listener failed: \(error.localizedDescription, privacy: .public)")
                    if once.claim() { ready(nil) }
                    self?.stop()
                case .cancelled:
                    if once.claim() { ready(nil) }
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.start(queue: queue)
        }
    }

    /// Stops listening and drops every open connection, except one whose
    /// reply is already being written: that one closes itself once the reply
    /// is out (`send`). Without that exception the sign-in's last page - the
    /// reply handed over just before `stop()` - reached the browser as a
    /// dropped connection rather than "Signed in". Safe to call twice.
    func stop() {
        queue.async { [self] in
            guard !stopped else { return }
            stopped = true
            listener?.cancel()
            listener = nil
            for (id, connection) in connections where !sending.contains(id) { connection.cancel() }
            connections = connections.filter { sending.contains($0.key) }
        }
    }

    // MARK: Connections (all on `queue`)

    private func accept(_ connection: NWConnection) {
        guard !stopped else { connection.cancel(); return }
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.forget(id)
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Self.idleTimeout) { [weak self] in
            guard let self, self.connections[id] != nil, !self.answered.contains(id) else { return }
            connection.cancel()
        }
        receive(on: connection, buffer: Data())
    }

    /// Connections whose request has been read and handed to `handler`, so
    /// the idle timer does not cut off a reply the handler is still working
    /// on. Only touched on `queue`.
    nonisolated(unsafe) private var answered: Set<ObjectIdentifier> = []

    /// Connections with a reply being written. Only touched on `queue`.
    nonisolated(unsafe) private var sending: Set<ObjectIdentifier> = []

    private func forget(_ id: ObjectIdentifier) {
        connections[id] = nil
        answered.remove(id)
        sending.remove(id)
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if buffer.count > Self.maximumRequestBytes {
                self.send(LoopbackHTTPResponse(status: 413, contentType: "text/plain", body: Data()), on: connection)
                return
            }
            switch Self.parse(buffer) {
            case .complete(let request):
                self.answered.insert(ObjectIdentifier(connection))
                let once = OnceFlag()
                self.handler(request) { [weak self] response in
                    guard once.claim(), let self else { return }
                    self.queue.async { self.send(response, on: connection) }
                }
            case .malformed:
                self.send(LoopbackHTTPResponse(status: 400, contentType: "text/plain", body: Data()), on: connection)
            case .incomplete:
                if isComplete || error != nil {
                    connection.cancel()
                } else {
                    self.receive(on: connection, buffer: buffer)
                }
            }
        }
    }

    private func send(_ response: LoopbackHTTPResponse, on connection: NWConnection) {
        sending.insert(ObjectIdentifier(connection))
        connection.send(content: response.serialized, completion: .contentProcessed { _ in connection.cancel() })
    }

    // MARK: Parsing

    enum Parse {
        case incomplete
        case malformed
        case complete(LoopbackHTTPRequest)
    }

    /// One request out of the bytes read so far. Pure, so a suite can feed it
    /// partial and broken input.
    static func parse(_ buffer: Data) -> Parse {
        let separator = Data("\r\n\r\n".utf8)
        guard let end = buffer.range(of: separator) else { return .incomplete }
        guard let head = String(data: buffer[buffer.startIndex..<end.lowerBound], encoding: .utf8) else {
            return .malformed
        }
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ").map(String.init)
        guard requestLine.count == 3, requestLine[2].hasPrefix("HTTP/1.") else { return .malformed }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { return .malformed }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "0") ?? -1
        guard length >= 0 else { return .malformed }
        let body = buffer[end.upperBound...]
        guard body.count >= length else { return .incomplete }
        return .complete(LoopbackHTTPRequest(method: requestLine[0], target: requestLine[1], headers: headers,
                                             body: Data(body.prefix(length))))
    }
}

/// Lets exactly one of several racing callers through.
final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    /// Guarded by `lock`.
    nonisolated(unsafe) private var claimed = false

    /// `true` for the first caller only.
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !claimed else { return false }
        claimed = true
        return true
    }
}
