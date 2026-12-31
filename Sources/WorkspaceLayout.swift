import Foundation
import CoreGraphics
import CryptoKit

struct WorkspacePlacement: Codable, Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    init(frame: CGRect, display: CGRect) {
        x = (frame.minX - display.minX) / display.width
        y = (frame.minY - display.minY) / display.height
        width = frame.width / display.width
        height = frame.height / display.height
    }

    func frame(in display: CGRect) -> CGRect? {
        guard [x,y,width,height].allSatisfy(\.isFinite), width > 0, height > 0,
              display.width > 0, display.height > 0 else { return nil }
        let w = min(display.width, max(100, width * display.width))
        let h = min(display.height, max(80, height * display.height))
        return CGRect(x: min(display.maxX - w, max(display.minX, display.minX + x * display.width)),
                      y: min(display.maxY - h, max(display.minY, display.minY + y * display.height)),
                      width: w, height: h)
    }
}

enum WorkspaceIdentity {
    static func digest(bundle: String, title: String, salt: UUID) -> String {
        SHA256.hash(data: Data((salt.uuidString + "\u{0}" + bundle + "\u{0}" + title).utf8))
            .map { String(format: "%02x", $0) }.joined()
    }
}

/// Repeated project words across apps are suggestions, never automatic saves.
enum WorkspaceSuggestions {
    struct Group {
        let label: String
        let indices: [Int]
    }

    private static func words(_ text: String) -> [String] {
        text.prefix(512).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Words that never name a project: common ones, and the names of the apps in the list.
    static func exclusions(_ entries: [(app: String, title: String)]) -> Set<String> {
        var exclude: Set<String> = ["google", "chrome", "safari", "microsoft", "code", "window", "file", "edit", "welcome", "untitled", "document", "page", "home", "teams", "inbox", "preview", "copy", "https", "chat", "with", "from", "this", "your", "test", "open", "work", "apple", "docx", "xlsx", "settings", "dashboard", "desktop", "search", "downloads"]
        for entry in entries { exclude.formUnion(words(entry.app.lowercased())) }
        return exclude
    }

    /// The words of a title that could name a project, as written and in order.
    static func projectWords(_ title: String, excluding exclude: Set<String>) -> [String] {
        words(title).filter { word in
            (4...24).contains(word.count) && word.contains(where: { $0.isLetter }) && !exclude.contains(word.lowercased())
        }
    }

    static func groups(_ entries: [(app: String, title: String)]) -> [Group] {
        let exclude = exclusions(entries)
        var labels = [String: String](), hits = [String: [Int]]()
        for (index, entry) in entries.enumerated() {
            for word in projectWords(entry.title, excluding: exclude) {
                let key = word.lowercased()
                guard hits[key]?.last != index else { continue }
                labels[key] = word
                hits[key, default: []].append(index)
            }
        }
        var seen = Set<[Int]>()
        return hits.keys.sorted { left, right in
            let a = hits[left]?.count ?? 0, b = hits[right]?.count ?? 0
            return a == b ? left < right : a > b
        }.compactMap { key -> Group? in
            guard let indices = hits[key], (2...32).contains(indices.count),
                  Set(indices.map { entries[$0].app }).count > 1,
                  seen.insert(indices).inserted, let label = labels[key] else { return nil }
            return Group(label: label, indices: indices)
        }.prefix(3).map { $0 }
    }
}
