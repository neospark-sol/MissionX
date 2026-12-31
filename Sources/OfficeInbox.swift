import Foundation
import Darwin

/// Serialise package generation off the main thread. No Office app or UI is needed.
actor OfficeEncoder {
    static let shared = OfficeEncoder()
    func encode(_ request: OfficeInbox) throws -> Data {
        try OfficeDocuments.archive(app: request.app, title: request.title, content: request.content)
    }
}

struct OfficeInbox: Sendable {
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("MissionX Inbox", isDirectory: true)
    let app: OfficeApp
    let title: String
    let content: String

    init?(_ args: [String: Any]) {
        guard Set(args.keys) == ["guideId", "title", "content"],
              let proposal = OfficeProposal(args), let draft = proposal.draft else { return nil }
        let name = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.hasPrefix("."), name.utf8.count <= 160,
              name.rangeOfCharacter(from: .newlines) == nil,
              !name.unicodeScalars.contains(where: { $0.properties.generalCategory == .format }),
              !draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !draft.content.unicodeScalars.contains(where: {
                  ($0.value < 32 && ![9,10,13].contains($0.value)) || [0xfffe,0xffff].contains($0.value)
              }) else { return nil }
        app = proposal.guide.app
        title = name
        content = draft.content
    }

    /// Recheck the actual permission after encoding. A path never comes from the chat.
    func publish(_ data: Data, state: ConsoleState, away: Bool, enabled: Bool,
                 folder: URL = Self.folder) throws -> String {
        let failure = OfficeDocuments.Failure.destination
        guard state.permits("missionx_save_office", away: away, health: false, queue: false, officeSaving: enabled),
              !data.isEmpty, mkdir(folder.path, 0o700) == 0 || errno == EEXIST else { throw failure }
        let dir = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dir >= 0 else { throw failure }
        defer { close(dir) }
        var attributes = stat()
        guard fstat(dir, &attributes) == 0, attributes.st_uid == getuid(),
              attributes.st_mode & 0o077 == 0 else { throw failure }

        // Anchor both operations to the same private directory. Only complete files
        // become visible, and even a dangling symlink reserves its name.
        let temp = ".save-" + UUID().uuidString
        let fd = openat(dir, temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw failure }
        defer { unlinkat(dir, temp, 0) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.synchronize()
        try handle.close()
        let ext = app.fileExtension
        let base = title.lowercased().hasSuffix("." + ext) ? String(title.dropLast(ext.count + 1)) : title
        for copy in 1...1000 {
            let name = base + (copy == 1 ? "" : " (\(copy))") + "." + ext
            if renameatx_np(dir, temp, dir, name, UInt32(RENAME_EXCL)) == 0 {
                return "~/MissionX Inbox/" + name
            }
            guard errno == EEXIST else { throw failure }
        }
        throw failure
    }
}
