import Foundation
import CryptoKit
import Combine

enum AwayAction: String, CaseIterable, Codable {
    case show, minimize, maximize, close, workspace
    var title: String {
        switch self {
        case .show: return "Show windows"
        case .minimize: return "Minimise all listed windows"
        case .maximize: return "Maximise all listed windows"
        case .close: return "Close all listed windows"
        case .workspace: return "Restore set"
        }
    }
}

struct AwayRequest: Identifiable, Codable, Equatable {
    let id: UUID
    let action: AwayAction
    let target: String
    let expiresAt: Int
    var approved: Bool

    var summary: [String: Any] {
        ["id": id.uuidString.lowercased(), "action": action.rawValue, "target": target,
         "expiresAt": expiresAt, "approved": approved]
    }

    // Targets are data only. Reject invisible directional overrides and line breaks
    // so the approval screen cannot obscure the action or its destination.
    static func clean(_ value: String) -> String? {
        let text = value.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text.utf8.count <= 128,
              !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0)
                  || CharacterSet.newlines.contains($0) || $0.properties.generalCategory == .format })
        else { return nil }
        return text
    }
}

enum AwayError: String, Error {
    case invalid = "Choose a supported action and one app or workspace name."
    case missing = "This request expired or was already reviewed."
    case full = "The inbox is full. Review or discard a request first."
    case storage = "The Mac could not access the encrypted inbox. Check Away Mode on the Mac."
}

/// Persist requests only on this Mac. No file contains grant tokens, window IDs or live titles.
@MainActor final class AwayQueue: ObservableObject {
    static let limit = 12
    static let lifetime = 24 * 60 * 60
    @Published private(set) var items: [AwayRequest] = []
    @Published private(set) var storageError = false
    private let file: URL
    private let key: SymmetricKey?
    private let clock: () -> Int
    private var now: Int { clock() }

    init(file: URL, secret: String?, clock: @escaping () -> Int = { Int(Date().timeIntervalSince1970) }) {
        self.file = file
        self.clock = clock
        self.key = secret.map { HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data($0.utf8)),
            info: Data("MissionX local away inbox v1".utf8), outputByteCount: 32) }
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            guard let key, (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= 65536 else { throw AwayError.storage }
            let data = try AES.GCM.open(AES.GCM.SealedBox(combined: Data(contentsOf: file)), using: key)
            let list = try JSONDecoder().decode([AwayRequest].self, from: data)
            guard list.count <= Self.limit, Set(list.map(\.id)).count == list.count,
                  list.allSatisfy({ AwayRequest.clean($0.target) == $0.target }) else { throw AwayError.storage }
            items = list
            prune()
        } catch { storageError = true }
    }

    private func save(_ list: [AwayRequest]) throws {
        do {
            guard let key else { throw AwayError.storage }
            if list.isEmpty {
                if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            } else {
                guard let data = try AES.GCM.seal(JSONEncoder().encode(list), using: key).combined else { throw AwayError.storage }
                try data.write(to: file, options: .atomic)
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            }
            items = list
            storageError = false
        } catch { storageError = true; throw AwayError.storage }
    }

    func prune() {
        let time = now
        let valid = items.filter { $0.expiresAt > time && $0.expiresAt <= time + Self.lifetime }
        if valid.count != items.count {
            items = valid
            try? save(valid)
        }
    }

    func enqueue(action: String, target: String) throws -> AwayRequest {
        prune()
        guard !storageError else { throw AwayError.storage }
        guard let type = AwayAction(rawValue: action), let clean = AwayRequest.clean(target) else { throw AwayError.invalid }
        if let existing = items.first(where: { $0.action == type && $0.target == clean }) { return existing }
        guard items.count < Self.limit else { throw AwayError.full }
        let item = AwayRequest(id: UUID(), action: type, target: clean, expiresAt: now + Self.lifetime, approved: false)
        try save(items + [item])
        return item
    }

    @discardableResult func update(_ id: UUID, approve: Bool) throws -> AwayRequest {
        prune()
        guard !storageError else { throw AwayError.storage }
        var list = items
        guard let index = list.firstIndex(where: { $0.id == id }) else { throw AwayError.missing }
        let item = list[index]
        if approve { list[index].approved = true } else { list.remove(at: index) }
        try save(list)
        return item
    }

    func clear() throws { try save([]) }
}

enum ConsoleState: Equatable {
    case unavailable, locked, unlocked

    static func resolve(onConsole: Bool?, loggedIn: Bool?, correctUser: Bool, screenLocked: Bool?, observedLock: Bool) -> Self {
        guard onConsole == true, loggedIn == true, correctUser else { return .unavailable }
        // macOS normally omits the lock flag when unlocked.
        return observedLock || screenLocked == true ? .locked : .unlocked
    }

    func permits(_ name: String, away: Bool, health: Bool, queue: Bool, officeSaving: Bool = false) -> Bool {
        guard self != .unavailable else { return false }
        switch name {
        case "missionx_save_office": return officeSaving && (self == .unlocked || away)
        case "missionx_status", "missionx_activity": return self == .unlocked || away
        case "missionx_health": return away && health
        case "missionx_network": return self == .unlocked || (away && health)
        case "missionx_queue", "missionx_cancel_queued", "missionx_phone_approve": return away && queue
        case "missionx_phone_status": return away
        default: return self == .unlocked
        }
    }
}
