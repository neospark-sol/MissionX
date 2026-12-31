import Foundation

/// Reads the top level of one folder, without Spotlight, so a file that arrived a moment ago is found.
/// It never goes into subfolders and never follows a link.
enum FolderListing {
    static let limit = 8

    /// Newest first, by the date an item arrived in the folder, else by the date it changed.
    /// Nil means the folder could not be read, which is not the same as an empty folder.
    static func newest(in root: URL, kind: FileKind? = nil, words: [String] = []) -> [DownloadDocument]? {
        let root = root.standardizedFileURL
        let keys: Set<URLResourceKey> = [.isHiddenKey, .isAliasFileKey, .isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey,
                                         .addedToDirectoryDateKey, .contentModificationDateKey]
        guard let folder = try? root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              folder.isDirectory == true, folder.isSymbolicLink != true,
              let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return nil }
        var found = [(document: DownloadDocument, date: Date)]()
        for name in names where !name.hasPrefix(".") && DownloadDocument.named(name, words: words) {
            let url = root.appendingPathComponent(name, isDirectory: false)
            guard DownloadDocument.accepts(url, in: root), let values = try? url.resourceValues(forKeys: keys),
                  values.isHidden != true, values.isSymbolicLink != true, values.isAliasFile != true,
                  values.isRegularFile == true || values.isDirectory == true else { continue }
            let isFolder = values.isDirectory == true
            if let kind, !kind.matches(url, isFolder: isFolder) { continue }
            let changed = values.contentModificationDate
            found.append((DownloadDocument(url: url, modified: changed, isFolder: isFolder),
                          values.addedToDirectoryDate ?? changed ?? .distantPast))
        }
        // The name settles a tie, so the same folder always gives the same order.
        return found.sorted { $0.date != $1.date ? $0.date > $1.date : $0.document.url.path < $1.document.url.path }
            .prefix(limit).map(\.document)
    }
}
