import Foundation
import Combine

/// Spotlight scopes use path strings. URLs can silently expand to the whole Mac.
enum FileScope: String, CaseIterable, Identifiable {
    case mac = "This Mac", downloads = "Downloads", documents = "Documents", desktop = "Desktop"
    var id: String { rawValue }
    var root: URL? {
        let directory: FileManager.SearchPathDirectory
        switch self {
        case .mac: return nil
        case .downloads: directory = .downloadsDirectory
        case .documents: directory = .documentDirectory
        case .desktop: directory = .desktopDirectory
        }
        return FileManager.default.urls(for: directory, in: .userDomainMask).first
    }
}

/// One sort of file, told by its extension only. Nothing is opened to find out.
enum FileKind: String, CaseIterable {
    case pdf, image, document, spreadsheet, presentation, video, audio, archive
    var extensions: Set<String> {
        switch self {
        case .pdf: return ["pdf"]
        case .image: return ["png","jpg","jpeg","gif","heic","heif","tif","tiff","webp","bmp","svg"]
        case .document: return ["doc","docx","pages","rtf","rtfd","txt","md","odt"]
        case .spreadsheet: return ["xls","xlsx","xlsm","numbers","csv","tsv","ods"]
        case .presentation: return ["ppt","pptx","key","odp"]
        case .video: return ["mp4","mov","m4v","avi","mkv","webm"]
        case .audio: return ["mp3","m4a","wav","aac","flac","aif","aiff","ogg"]
        case .archive: return ["zip","rar","7z","tar","gz","tgz","bz2","xz"]
        }
    }
    /// These formats can be a folder on disk that Finder shows as one file.
    private static let packages: Set<String> = ["pages","numbers","key","rtfd"]
    func matches(_ url: URL, isFolder: Bool) -> Bool {
        let ending = url.pathExtension.lowercased()
        return extensions.contains(ending) && (!isFolder || Self.packages.contains(ending))
    }
}

struct DownloadDocument: Identifiable {
    let url: URL
    let modified: Date?
    var contentMatch = false
    var isFolder = false
    var id: URL { url }
    // Open is offered only for familiar document and media formats. Other
    // indexed items (including folders and source files) are revealed in Finder.
    static let extensions: Set<String> = ["pdf","doc","docx","xls","xlsx","ppt","pptx","pages","numbers","key","rtf","txt","csv","md","odt","png","jpg","jpeg","gif","heic","tif","tiff","webp","mp3","m4a","wav","aac","flac","mp4","mov","m4v"]
    var canOpen: Bool { !isFolder && !url.hasDirectoryPath && Self.extensions.contains(url.pathExtension.lowercased()) }
    var location: String {
        let path = url.deletingLastPathComponent().path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    static func accepts(_ url: URL, in root: URL) -> Bool {
        guard url.isFileURL, url.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path == "/" ? "/" : root.standardizedFileURL.path + "/") else { return false }
        let components = url.standardizedFileURL.pathComponents.dropFirst(root.standardizedFileURL.pathComponents.count)
        let excluded: Set<String> = ["library","system","applications","bin","sbin","usr","private","dev","cores","network"]
        let bundles: Set<String> = ["app","appex","framework","bundle","plugin","kext","xpc","scptd","workflow","saver"]
        return !components.contains { component in
            component.hasPrefix(".") || excluded.contains(component.lowercased()) ||
                bundles.contains((component as NSString).pathExtension.lowercased())
        }
    }

    static func words(_ input: String) -> [String] {
        guard input.utf8.count <= 512 else { return [] }
        let ignored: Set<String> = ["a","the","i","did","my","me","find","get","show","for","from","in","of","on","folder","folders","downloads","download","desktop","file","files","document","documents","please","open","saved","called","mac","this","computer","with","containing","contains"]
        let words = input.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            .filter { !ignored.contains($0) }
        guard words.count <= 12, words.contains(where: { $0.count >= 2 }) else { return [] }
        return words
    }

    static func named(_ name: String, words: [String]) -> Bool {
        words.allSatisfy { word in
            extensions.contains(word) ? name.lowercased().hasSuffix("." + word) : name.localizedStandardContains(word)
        }
    }
}

/// Only indexed local metadata is queried. Filename results arrive first, then
/// content matches. The query stops after gathering and keeps at most 12 items.
final class Downloads: ObservableObject {
    @Published private(set) var documents: [DownloadDocument] = []
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    @Published private(set) var total = 0
    /// More was found than is read, and the places were not all filled, so a match may have been missed.
    private(set) var cut = false
    private var query: NSMetadataQuery?
    private var work: DispatchWorkItem?
    private var observer: NSObjectProtocol?
    private var request = UUID()
    /// Applied before the cap of 12, so files of another kind never use up the places.
    private var kind: FileKind?
    /// The bridge to a chat allows 15 seconds, so a slow index still answers inside it.
    static let patience: TimeInterval = 9
    /// Keeps the work on the main thread bounded, even for very broad queries.
    private static let most = 2000

    static func predicate(words: [String], includeContents: Bool) -> NSPredicate {
        let clauses = words.map { word -> NSPredicate in
            let filename = DownloadDocument.extensions.contains(word)
                ? NSPredicate(format: "%K ENDSWITH[cd] %@", NSMetadataItemFSNameKey, "." + word)
                : NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, word)
            guard includeContents, !DownloadDocument.extensions.contains(word) else { return filename }
            return NSCompoundPredicate(orPredicateWithSubpredicates: [filename,
                NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemTextContentKey, word)])
        }
        return clauses.count == 1 ? clauses[0] : NSCompoundPredicate(andPredicateWithSubpredicates: clauses)
    }

    func search(_ input: String, scope: FileScope = .mac, includeContents: Bool = true, kind: FileKind? = nil) {
        stop()
        self.kind = kind
        request = UUID()
        let expected = request
        documents = []
        total = 0
        failed = false
        cut = false
        let words = DownloadDocument.words(input)
        guard !words.isEmpty else { return }
        // A location explicitly named in the phrase narrows the default scope.
        let phrase = input.lowercased().split { !$0.isLetter }.map(String.init)
        var effective = scope
        if scope == .mac {
            if phrase.contains("downloads") { effective = .downloads }
            else if phrase.contains("desktop") { effective = .desktop }
            else if phrase.contains("documents") && (phrase.contains("in") || phrase.contains("folder")) { effective = .documents }
        }
        let keys: Set<URLResourceKey> = [.volumeIsLocalKey]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: []) ?? []
        let remote = volumes.filter { (try? $0.resourceValues(forKeys: keys).volumeIsLocal) != true }
        let roots: [URL]
        if effective == .mac {
            roots = volumes.filter { (try? $0.resourceValues(forKeys: keys).volumeIsLocal) == true }
        } else if let root = effective.root { roots = [root] }
        else { failed = true; return }
        guard !roots.isEmpty else { failed = true; return }
        loading = true
        let start = DispatchWorkItem { [weak self] in
            guard let self, self.request == expected else { return }
            self.gather(words: words, roots: roots, remote: remote, expected: expected,
                        contents: false, expand: includeContents)
        }
        work = start
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: start)
    }

    private func gather(words: [String], roots: [URL], remote: [URL], expected: UUID, contents: Bool, expand: Bool) {
        let q = NSMetadataQuery()
        query = q
        q.searchScopes = roots.contains(where: { $0.path == "/" }) ? [NSMetadataQueryLocalComputerScope] : roots.map(\.path)
        q.predicate = Self.predicate(words: words, includeContents: contents)
        q.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemFSContentChangeDateKey, ascending: false)]
        observer = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering,
            object: q, queue: .main) { [weak self, weak q] _ in
            guard let self, let q, self.query === q, self.request == expected else { return }
            self.collect(q, words: words, roots: roots, remote: remote, contents: contents)
            self.finishQuery()
            if !contents && expand && self.documents.count < 12 {
                self.gather(words: words, roots: roots, remote: remote, expected: expected, contents: true, expand: false)
            } else { self.loading = false }
        }
        guard q.start() else { failed = true; finishQuery(); loading = false; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { [weak self, weak q] in
            guard let self, let q, self.query === q, self.request == expected else { return }
            // Keep what was gathered so far. `failed` still says that the search did not finish.
            self.collect(q, words: words, roots: roots, remote: remote, contents: contents)
            self.failed = true
            self.finishQuery()
            self.loading = false
        }
    }

    private func collect(_ q: NSMetadataQuery, words: [String], roots: [URL], remote: [URL], contents: Bool) {
        q.disableUpdates()
        var seen = Set(documents.map(\.url))
        var accepted = 0
        for i in 0..<min(q.resultCount, Self.most) {
            guard let item = q.result(at: i) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { continue }
            let url = URL(fileURLWithPath: path, isDirectory: false).standardizedFileURL
            guard roots.contains(where: { DownloadDocument.accepts(url, in: $0) }),
                  !remote.contains(where: { url.path == $0.path || url.path.hasPrefix($0.path + "/") }) else { continue }
            // Do not include executable or symlink metadata, even if renamed.
            let types = item.value(forAttribute: NSMetadataItemContentTypeTreeKey) as? [String] ?? []
            guard !types.contains(where: { ["public.executable","com.apple.application-bundle","public.symlink","com.apple.alias-file"].contains($0) }) else { continue }
            let isFolder = types.contains("public.folder")
            if let kind, !kind.matches(url, isFolder: isFolder) { continue }
            accepted += 1
            if accepted > 12 && documents.count == 12 { break }
            guard seen.insert(url).inserted, documents.count < 12 else { continue }
            let date = item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date
            documents.append(DownloadDocument(url: url, modified: date,
                contentMatch: contents && !DownloadDocument.named(url.lastPathComponent, words: words),
                isFolder: isFolder))
        }
        total = max(total, accepted)
        if q.resultCount > Self.most, documents.count < 12 { cut = true }
    }

    private func finishQuery() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        query?.stop()
        query = nil
    }

    func stop() {
        request = UUID()
        work?.cancel()
        work = nil
        finishQuery()
        loading = false
    }
}
