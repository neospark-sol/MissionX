import Foundation
import CryptoKit

@main struct BridgeTests {
    @MainActor static func main() throws {
        var count = 0
        func check(_ name: String, _ value: Bool) {
            precondition(value, name)
            count += 1
        }
        let secret = String(repeating: "a", count: 64)
        let key = SymmetricKey(data: Data(secret.utf8))
        let body = Data("{\"tool\":\"status\"}".utf8)
        let nonce = "12345678-1234-4234-8234-123456789abc"
        let prefix = "1770000000\n\(nonce)\n"
        let signature = HMAC<SHA256>.authenticationCode(for: Data(prefix.utf8) + body, using: key)
            .map { String(format: "%02x", $0) }.joined()
        let header = "POST /v1/tool HTTP/1.1\r\nHost: local\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nX-MissionX-Time: 1770000000\r\nX-MissionX-Nonce: \(nonce)\r\nX-MissionX-Signature: \(signature)\r\n\r\n"
        let request = Data(header.utf8) + body
        if case .request(let parsed) = BridgeRequest.parse(request) {
            check("signature", parsed.validSignature(key))
            check("wrong key", !parsed.validSignature(SymmetricKey(data: Data(repeating: 0, count: 64))))
            check("exact bytes", parsed.body == body)
        } else { preconditionFailure("valid request") }
        let escaped = try JSONSerialization.data(withJSONObject: ["content": String(repeating: "\"", count: 10000)])
        let larger = header.replacingOccurrences(of: "Content-Length: \(body.count)", with: "Content-Length: \(escaped.count)")
        if case .request(let parsed) = BridgeRequest.parse(Data(larger.utf8) + escaped) {
            check("escaped Office content", parsed.body == escaped)
        } else { preconditionFailure("escaped Office content") }
        for bad in [
            header.replacingOccurrences(of: "POST", with: "GET"),
            header.replacingOccurrences(of: "/v1/tool", with: "/v1/tool?x=1"),
            header.replacingOccurrences(of: "Host: local", with: "Host: local\r\nContent-Length: 17"),
            header.replacingOccurrences(of: "Host: local", with: "Host: local\r\nTransfer-Encoding: chunked"),
            header.replacingOccurrences(of: "Content-Length: \(body.count)", with: "Content-Length: 24577"),
            header.replacingOccurrences(of: nonce, with: nonce.uppercased()),
            header.replacingOccurrences(of: signature, with: signature.uppercased())
        ] {
            if case .invalid = BridgeRequest.parse(Data(bad.utf8) + body) { count += 1 }
            else { preconditionFailure("malformed request accepted") }
        }
        if case .incomplete = BridgeRequest.parse(Data(header.utf8)) { count += 1 }
        else { preconditionFailure("fragmented body") }
        if case .invalid = BridgeRequest.parse(request + Data("garbage".utf8)) { count += 1 }
        else { preconditionFailure("trailing data") }
        print("\(count) parser and signature checks passed")
    }
}
