import AppKit

/// File search for an authenticated chat. It reuses the local Spotlight search and
/// its exclusions, or reads one of three named folders, returns names and folders only, and hands out short-lived IDs.
/// A chat can never supply a path.
@MainActor final class RemoteFind {
    static let shared = RemoteFind()
    static let settingKey = "remoteFileSearch"
    /// On unless the owner switches it off in the MissionX menu.
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: settingKey) }
    }
    enum Failure: String, Error {
        case off = "File search from chats is switched off in the MissionX menu on this Mac."
        case query = "Give a short description with at least one word of two letters or more."
        case options = "Give a query, a folder or both. The folder can be downloads, desktop or documents. The kind can be pdf, image, document, spreadsheet, presentation, video, audio or archive."
        case busy = "Another search is still running. Try again in a moment."
        case reading = "MissionX is still reading a folder. Answer any question on the Mac's screen, then try again."
        case expired = "That result expired or the file changed. Search again."
    }
    private struct Lease {
        let url: URL
        let canOpen: Bool
        let expires: Date
        /// The file the lease was given for, so a replacement at the same path is refused.
        let device: dev_t
        let inode: ino_t
    }
    private var leases = [String: Lease]()
    private var searching = false
    /// A folder is still being read. That can go on after its search gave up, while macOS waits for the owner's answer.
    private var reading = false
    private let files = Downloads()

    func clear() { leases.removeAll() }

    /// What a chat asked for. A folder is one of three names, never a path.
    struct Request {
        var query: String?
        var kind: FileKind?
        var folder: FileScope?
        var newest = false
    }
    private static let folders: [String: FileScope] = ["downloads": .downloads, "desktop": .desktop, "documents": .documents]

    static func request(_ args: [String: Any]) throws -> Request {
        var request = Request()
        guard Set(args.keys).isSubset(of: ["query", "kind", "folder", "newest"]),
              args["query"] != nil || args["folder"] != nil else { throw Failure.options }
        if let value = args["query"] {
            guard let raw = value as? String, let text = AwayRequest.clean(raw),
                  !DownloadDocument.words(text).isEmpty else { throw Failure.query }
            request.query = text
        }
        if let value = args["kind"] {
            guard let kind = (value as? String).flatMap(FileKind.init(rawValue:)) else { throw Failure.options }
            request.kind = kind
        }
        if let value = args["folder"] {
            guard let folder = (value as? String).flatMap({ folders[$0] }) else { throw Failure.options }
            request.folder = folder
        }
        if let value = args["newest"] {
            guard let newest = value as? Bool else { throw Failure.options }
            request.newest = newest
        }
        return request
    }

    private static let day: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format
    }()

    /// Filename matches only. File contents are never searched for a chat.
    /// `complete` is false when the search failed, timed out or found too much to read, so "nothing found" is not claimed.
    func search(_ request: Request) async throws -> (rows: [[String: Any]], complete: Bool) {
        guard Self.enabled else { throw Failure.off }
        guard !searching else { throw Failure.busy }
        guard request.folder?.root == nil || !reading else { throw Failure.reading }
        searching = true
        defer { searching = false; files.stop() }
        let end = ContinuousClock.now.advanced(by: .seconds(Downloads.patience + 1))
        var documents = [DownloadDocument]()
        var complete = false
        if let root = request.folder?.root {
            // Read off the main thread: the first read can wait for the owner to answer a macOS permission question.
            let kind = request.kind, words = request.query.map(DownloadDocument.words) ?? []
            var listing: [DownloadDocument]?
            reading = true
            Task {
                listing = await Task.detached { FolderListing.newest(in: root, kind: kind, words: words) }.value
                reading = false
            }
            try await wait(until: end) { reading }
            documents = listing ?? []
            complete = listing != nil
        } else if let query = request.query {
            files.search(query, includeContents: false, kind: request.kind)
            try await wait(until: end) { files.loading }
            documents = files.documents
            if request.newest { documents.sort { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) } }
            complete = !files.failed && !files.loading && !files.cut
        }
        // The owner may have locked the Mac or switched file search off during the search.
        guard AppNavigator.available(true) else { throw AppFailure.locked }
        guard Self.enabled else { throw Failure.off }
        let now = Date()
        leases = leases.filter { $0.value.expires > now }
        return (documents.prefix(8).compactMap { document in
            var info = stat()
            guard lstat(document.url.path, &info) == 0 else { return nil }
            // Room is made by dropping the oldest lease, so every ID handed out can be used.
            if leases.count >= 200, let oldest = leases.min(by: { $0.value.expires < $1.value.expires })?.key { leases[oldest] = nil }
            let id = UUID().uuidString.lowercased()
            leases[id] = Lease(url: document.url, canOpen: document.canOpen, expires: now.addingTimeInterval(300),
                               device: info.st_dev, inode: info.st_ino)
            var row: [String: Any] = ["resultId": id, "name": String(document.url.lastPathComponent.prefix(255)),
                                      "folder": document.location, "canOpen": document.canOpen, "isFolder": document.isFolder]
            if let modified = document.modified {
                row["daysOld"] = max(0, Int(now.timeIntervalSince(modified) / 86400))
                row["modified"] = Self.day.string(from: modified)
            }
            return row as [String: Any]?
        }, complete)
    }

    private func wait(until end: ContinuousClock.Instant, while busy: () -> Bool) async throws {
        while busy() && ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(100))
            guard AppNavigator.available(true) else { throw AppFailure.locked }
        }
    }

    /// The file or folder an ID was given for. It must still be the same plain item at the same path, never a link.
    private func leased(_ id: String) throws -> (lease: Lease, isFile: Bool) {
        guard let lease = leases[id], lease.expires > Date() else { throw Failure.expired }
        var info = stat()
        guard lstat(lease.url.path, &info) == 0, [S_IFREG, S_IFDIR].contains(info.st_mode & S_IFMT),
              info.st_dev == lease.device, info.st_ino == lease.inode,
              lease.url.resolvingSymlinksInPath().path == lease.url.path else { leases[id] = nil; throw Failure.expired }
        return (lease, (info.st_mode & S_IFMT) == S_IFREG)
    }

    /// For choosing a found file in an open panel. Folders are refused. The path stays on the Mac.
    func file(_ id: String) throws -> URL {
        guard Self.enabled else { throw Failure.off }
        let found = try leased(id)
        guard found.isFile else { throw Failure.expired }
        return found.lease.url
    }

    /// Opens a familiar document type in its default app, or shows anything else in Finder.
    func open(_ args: [String: Any]) throws -> [String: Any] {
        guard Self.enabled else { throw Failure.off }
        let keys = Set(args.keys)
        guard keys == ["resultId"] || (keys == ["resultId", "reveal"] && args["reveal"] is Bool),
              let id = args["resultId"] as? String else { throw Failure.expired }
        let found = try leased(id)
        let url = found.lease.url
        let reveal = args["reveal"] as? Bool == true || !found.lease.canOpen || !found.isFile
        if reveal { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        else { guard NSWorkspace.shared.open(url) else { throw Failure.expired } }
        return ["state": reveal ? "revealed" : "opened", "name": String(url.lastPathComponent.prefix(255))]
    }
}
