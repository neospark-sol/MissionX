import Foundation

/// What App Control did, kept on this Mac for the owner for seven days: one line for each step and a
/// small picture after it. Nothing here is ever sent to a chat.
struct ControlRecord {
    static let days = 7, typed = 200
    let folder: URL

    private static func format(_ pattern: String, _ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        format.dateFormat = pattern
        return format.string(from: date)
    }

    /// Makes the folder, private to this account. False when that could not be done, and then nothing is written.
    @discardableResult func prepare() -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var info = stat()
        guard lstat(folder.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == getuid() else { return false }
        return (info.st_mode & 0o777) == 0o700 || chmod(folder.path, 0o700) == 0
    }
    /// False when the file could not be opened or written.
    private func write(_ data: Data, to name: String, append: Bool) -> Bool {
        let descriptor = Darwin.open(folder.appendingPathComponent(name).path,
                                     O_WRONLY | O_CREAT | O_NOFOLLOW | (append ? O_APPEND : O_TRUNC), 0o600)
        guard descriptor >= 0 else { return false }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do { try file.write(contentsOf: data) } catch { return false }
        return true
    }

    /// True only when the line was written. A picture that could not be written is left out of it.
    @discardableResult func add(app: String, what: String, verdict: String, outcome: String, detail: String = "", typed: String? = nil, picture: Data? = nil,
             now: Date = Date()) -> Bool {
        guard prepare() else { return false }
        var line = ["time": Self.format("yyyy-MM-dd'T'HH:mm:ssXXX", now), "app": app, "what": what, "verdict": verdict, "outcome": outcome]
        if !detail.isEmpty { line["detail"] = detail }
        if let typed { line["typed"] = String(typed.prefix(Self.typed)) }
        if let picture {
            let name = Self.format("yyyy-MM-dd-HHmmss-SSS", now) + ".jpg"
            if write(picture, to: name, append: false) { line["picture"] = name }
        }
        guard var data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys, .withoutEscapingSlashes]) else { return false }
        data.append(10)
        return write(data, to: Self.format("yyyy-MM-dd", now) + ".jsonl", append: true)
    }

    /// Deletes this record's own files from more than seven days ago. Anything else in the folder is left alone.
    func prune(now: Date = Date()) {
        guard let oldest = Calendar(identifier: .gregorian).date(byAdding: .day, value: -Self.days, to: now) else { return }
        let first = Self.format("yyyy-MM-dd", oldest), own = "^[0-9]{4}-[0-9]{2}-[0-9]{2}(\\.jsonl|-[0-9]{6}-[0-9]{3}\\.jpg)$"
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where name.range(of: own, options: .regularExpression) != nil && name.prefix(10) < first {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}
