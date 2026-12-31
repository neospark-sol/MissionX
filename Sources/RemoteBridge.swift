import Foundation
import CryptoKit
import Darwin
import Network
import Combine

@MainActor final class RemoteAvailability: ObservableObject {
    static let shared = RemoteAvailability()
    @Published fileprivate(set) var listening = false
}

/// A disabled-by-default loopback transport. The cloud edge signs exact request
/// bytes. The application handler owns tool authorization and user confirmation.
@MainActor
final class RemoteBridge {
    typealias Handler = @MainActor (Data, @escaping (Data) -> Void) -> Void
    private let handler: Handler
    private var listener: NWListener?
    private var key: SymmetricKey?
    private var clients: [UUID: Client] = [:]
    private var nonces: [String: TimeInterval] = [:]
    private var recent: [TimeInterval] = []
    private(set) var isRunning = false {
        didSet { RemoteAvailability.shared.listening = isRunning }
    }

    private final class Client {
        let connection: NWConnection
        var input = Data()
        var replying = false
        init(_ connection: NWConnection) { self.connection = connection }
    }

    init(handler: @escaping Handler) { self.handler = handler }

    static var keyFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "org.missionx.MissionX", isDirectory: true)
            .appendingPathComponent("remote.key")
    }

    func start() {
        guard listener == nil else { return }
        guard let secret = Self.readKey(Self.keyFile.path) else { return }
        do {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 18741)
            let server = try NWListener(using: parameters)
            key = SymmetricKey(data: Data(secret.utf8))
            listener = server
            server.stateUpdateHandler = { [weak self, weak server] state in
                Task { @MainActor in
                    guard let self, let server, self.listener === server else { return }
                    if case .ready = state { self.isRunning = true }
                    if case .failed = state { self.stop() }
                }
            }
            server.newConnectionHandler = { [weak self, weak server] connection in
                Task { @MainActor in
                    guard let self, let server, self.listener === server,
                          self.clients.count < 8 else { connection.cancel(); return }
                    let id = UUID()
                    let client = Client(connection)
                    self.clients[id] = client
                    connection.start(queue: .main)
                    self.receive(id)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                        guard let self, self.clients[id]?.replying == false else { return }
                        self.close(id)
                    }
                }
            }
            server.start(queue: .main)
        } catch { stop() }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for client in clients.values { client.connection.cancel() }
        clients.removeAll()
        // Keep recent nonces across pause/resume until their signed timestamps expire.
        recent.removeAll()
        key = nil
        isRunning = false
    }

    private func close(_ id: UUID) {
        clients.removeValue(forKey: id)?.connection.cancel()
    }

    private func receive(_ id: UUID) {
        guard let client = clients[id], !client.replying else { return }
        client.connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] bytes, _, done, error in
            Task { @MainActor in
                guard let self, let current = self.clients[id], !current.replying else { return }
                if let bytes { current.input.append(bytes) }
                switch BridgeRequest.parse(current.input) {
                case .invalid:
                    self.respond(id, status: 400)
                case .incomplete:
                    if done || error != nil { self.close(id) }
                    else { self.receive(id) }
                case .request(let request):
                    guard error == nil, self.authorize(request) else { self.respond(id, status: 401); return }
                    current.replying = true
                    // Bound handlers that wait for local approval or an app response.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in self?.close(id) }
                    self.handler(request.body) { [weak self] result in
                        Task { @MainActor in self?.respond(id, status: 200, body: result) }
                    }
                }
            }
        }
    }

    private func authorize(_ request: BridgeRequest) -> Bool {
        guard let key else { return false }
        let now = Date().timeIntervalSince1970
        guard abs(now - request.time) <= 45 else { return false }
        nonces = nonces.filter { now - $0.value <= 90 }
        recent.removeAll { now - $0 >= 60 }
        guard nonces[request.nonce] == nil, recent.count < 120, nonces.count < 4096,
              request.validSignature(key) else { return false }
        nonces[request.nonce] = now
        recent.append(now)
        return true
    }

    private func respond(_ id: UUID, status: Int, body: Data? = nil) {
        guard let client = clients[id] else { return }
        // Mark once before sending so a duplicate handler completion is ignored.
        guard !client.input.isEmpty else { return }
        client.input = Data()
        client.replying = true
        let payload = body ?? Data("{\"error\":\"Request rejected\"}".utf8)
        guard payload.count <= 1_048_576 else { close(id); return }
        let reason = status == 200 ? "OK" : status == 401 ? "Unauthorized" : "Bad Request"
        var output = Data("HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(payload.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n".utf8)
        output.append(payload)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.close(id) }
        client.connection.send(content: output, completion: .contentProcessed { [weak self] _ in
            Task { @MainActor in self?.close(id) }
        })
    }

    static func readKey(_ path: String) -> String? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              (info.st_mode & 0o7777) == 0o600, info.st_uid == getuid(),
              (64...66).contains(info.st_size) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 67)
        let size = read(fd, &bytes, bytes.count)
        guard size == info.st_size else { return nil }
        let text = String(decoding: bytes.prefix(size), as: UTF8.self)
            .trimmingCharacters(in: .newlines)
        return BridgeRequest.lowerHex(text, length: 64) ? text : nil
    }
}

struct BridgeRequest {
    let body: Data
    let timestamp: String
    let time: TimeInterval
    let nonce: String
    let signature: Data
    enum Result { case incomplete, invalid, request(BridgeRequest) }

    static func lowerHex(_ value: String, length: Int) -> Bool {
        value.utf8.count == length && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    func validSignature(_ key: SymmetricKey) -> Bool {
        var signed = Data("\(timestamp)\n\(nonce)\n".utf8)
        signed.append(body)
        return HMAC<SHA256>.isValidAuthenticationCode(signature, authenticating: signed, using: key)
    }

    // A 10 kB Office body can double in size when JSON escapes quotes or tabs.
    static let maximumBody = 24 * 1024
    static func parse(_ input: Data) -> Result {
        guard input.count <= 8192 + 4 + maximumBody else { return .invalid }
        guard let separator = input.range(of: Data([13, 10, 13, 10])) else {
            return input.count > 8192 ? .invalid : .incomplete
        }
        guard separator.lowerBound <= 8192,
              let head = String(data: input[..<separator.lowerBound], encoding: .ascii) else { return .invalid }
        let lines = head.components(separatedBy: "\r\n")
        guard lines.first == "POST /v1/tool HTTP/1.1" else { return .invalid }
        var headers = [String: String]()
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { return .invalid }
            let name = String(line[..<colon]).lowercased()
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, name.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }),
                  !value.contains("\r"), !value.contains("\n"), headers[name] == nil else { return .invalid }
            headers[name] = value
        }
        guard let lengthString = headers["content-length"], !lengthString.isEmpty,
              lengthString.utf8.allSatisfy({ (48...57).contains($0) }),
              let length = Int(lengthString), (1...maximumBody).contains(length),
              headers["transfer-encoding"] == nil, headers["expect"] == nil,
              headers["host"] != nil,
              headers["content-type"]?.lowercased().split(separator: ";").first == "application/json",
              let timestamp = headers["x-missionx-time"], (1...12).contains(timestamp.count),
              timestamp.utf8.allSatisfy({ (48...57).contains($0) }), let time = TimeInterval(timestamp),
              let nonce = headers["x-missionx-nonce"], UUID(uuidString: nonce)?.uuidString.lowercased() == nonce,
              let hex = headers["x-missionx-signature"], lowerHex(hex, length: 64) else { return .invalid }
        let count = input.count - separator.upperBound
        guard count <= length else { return .invalid }
        guard count == length else { return .incomplete }
        let body = Data(input[separator.upperBound...])
        guard (try? JSONSerialization.jsonObject(with: body)) is [String: Any] else { return .invalid }
        let chars = Array(hex.utf8)
        func nibble(_ c: UInt8) -> UInt8 { c <= 57 ? c - 48 : c - 87 }
        let signature = Data(stride(from: 0, to: 64, by: 2).map { nibble(chars[$0]) * 16 + nibble(chars[$0 + 1]) })
        return .request(Self(body: body, timestamp: timestamp, time: time, nonce: nonce, signature: signature))
    }
}
