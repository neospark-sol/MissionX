import Foundation

@main struct FolderListingTests {
    static func main() throws {
        var count = 0
        func check(_ result: Bool, _ name: String) { precondition(result, name); count += 1 }
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent("MissionXFolderListing-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        func names(_ kind: FileKind? = nil, _ words: [String] = [], in folder: URL? = nil) -> [String]? {
            FolderListing.newest(in: folder ?? root, kind: kind, words: words)?.map(\.url.lastPathComponent)
        }
        check(names() == [], "an empty folder is empty, not unreadable")
        check(names(in: root.appendingPathComponent("missing")) == nil, "a missing folder is unreadable")

        // Each item arrives in the folder after the last one. The file system records when.
        func arrive() { Thread.sleep(forTimeInterval: 0.02) }
        func file(_ name: String, changed: TimeInterval = 0) throws {
            arrive()
            let url = root.appendingPathComponent(name)
            try Data("x".utf8).write(to: url)
            try manager.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000 + changed)], ofItemAtPath: url.path)
        }
        func folder(_ name: String) throws {
            arrive()
            try manager.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try file("Budget Maple.pdf", changed: 500)
        try file("Invoice.PDF", changed: 100)
        try file("Photo.heic")
        try file("Notes.txt")
        try file("Budget.xlsx")
        try folder("Letter.pages")
        try folder("Scans.pdf")
        check(names(.pdf) == ["Invoice.PDF", "Budget Maple.pdf"], "newest is when a file arrived, not when it was last changed")
        check(names(.document) == ["Letter.pages", "Notes.txt"], "a Pages package is a document")
        check(names(.image) == ["Photo.heic"], "image kind")
        check(names(.video) == [], "no match is empty")
        check(names(nil, ["budget"]) == ["Budget.xlsx", "Budget Maple.pdf"], "words filter")
        check(names(.pdf, ["budget", "maple"]) == ["Budget Maple.pdf"], "words and kind together")
        check(names() == ["Scans.pdf", "Letter.pages", "Budget.xlsx", "Notes.txt", "Photo.heic", "Invoice.PDF", "Budget Maple.pdf"], "everything, newest first")
        let all = FolderListing.newest(in: root) ?? []
        check(all.first?.isFolder == true && all.first?.canOpen == false, "a folder is marked as one")
        check(all.last?.modified == Date(timeIntervalSince1970: 1_700_000_500), "the date changed is kept")

        // Nothing hidden, linked, nested or bundled is listed.
        try file(".secret.pdf")
        try file("Quiet.pdf")
        var quiet = root.appendingPathComponent("Quiet.pdf"), hidden = URLResourceValues()
        hidden.isHidden = true
        try quiet.setResourceValues(hidden)
        try manager.createSymbolicLink(at: root.appendingPathComponent("Link.pdf"), withDestinationURL: root.appendingPathComponent("Invoice.PDF"))
        let alias = try root.appendingPathComponent("Invoice.PDF").bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(alias, to: root.appendingPathComponent("Alias.pdf"))
        try folder("Tool.app")
        try Data("x".utf8).write(to: root.appendingPathComponent("Scans.pdf/Inside.pdf"))
        check(names(.pdf) == ["Invoice.PDF", "Budget Maple.pdf"], "hidden files, links and nested files are left out")
        check(names()?.contains("Tool.app") == false, "apps are left out")
        let link = root.appendingPathComponent("Shortcut")
        try manager.createSymbolicLink(at: link, withDestinationURL: root.appendingPathComponent("Scans.pdf"))
        check(names(in: link) == nil, "a folder that is a link is not followed")

        for number in 1...10 { try file("Song \(number).mp3") }
        check(names(.audio) == (3...10).reversed().map { "Song \($0).mp3" }, "the newest eight only")

        // Every ending belongs to one kind, so a chat gets the same answer whichever kind it tries.
        let endings = FileKind.allCases.flatMap(\.extensions)
        check(Set(endings).count == endings.count, "no ending has two kinds")
        print("PASS: \(count) folder listing checks")
    }
}
