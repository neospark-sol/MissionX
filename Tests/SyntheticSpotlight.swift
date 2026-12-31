import Foundation
import CoreText
import CoreGraphics

private func makePDF(_ file: URL, _ text: String) throws {
    var bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
    guard let pdf = CGContext(file as CFURL, mediaBox: &bounds, nil) else { throw CocoaError(.fileWriteUnknown) }
    pdf.beginPDFPage(nil)
    let font = CTFontCreateWithName("Helvetica" as CFString, 16, nil)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text,
        attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
    pdf.textPosition = .init(x: 32, y: 660)
    CTLineDraw(line, pdf)
    pdf.endPDFPage()
    pdf.closePDF()
}

@MainActor func syntheticSpotlight(_ check: (String, Bool) -> Void) async throws {
    // Every query contains a per-run nonce. Never print, open or alter other files.
    guard let downloads = FileScope.downloads.root else { throw CocoaError(.fileNoSuchFile) }
    let fm = FileManager.default
    let id = UUID().uuidString
    let tag = "mx" + id.prefix(8).lowercased() + "qa"
    let root = downloads.appendingPathComponent("MXSynthetic-" + id, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let nested = root.appendingPathComponent("Archive", isDirectory: true)
    var owned = [URL]()
    defer {
        for file in owned.reversed() { try? fm.removeItem(at: file) }
        // rmdir only succeeds for empty directories. Never recursively remove user additions.
        _ = rmdir(nested.path)
        _ = rmdir(root.path)
        if fm.fileExists(atPath: root.path) { print("CLEANUP INCOMPLETE", root.path) }
        else { print("Fixture cleanup complete") }
    }
    try fm.createDirectory(at: nested, withIntermediateDirectories: false)
    func fixture(_ name: String, _ text: String, pdf: Bool = false, sub: Bool = false) throws -> URL {
        let url = (sub ? nested : root).appendingPathComponent(name)
        guard !fm.fileExists(atPath: url.path) else { throw CocoaError(.fileWriteFileExists) }
        owned.append(url)
        if pdf { try makePDF(url, text) }
        else { try text.write(to: url, atomically: true, encoding: .utf8) }
        return url
    }
    let brief = try fixture(tag + "-Quasar-Brief.PDF", "Synthetic volcano \(tag)opal", pdf: true, sub: true)
    let notes = try fixture(tag + "-Quasar-Brief.txt", "Synthetic notes sunflower")
    let content = try fixture("Lantern.txt", "A fictional inventory \(tag)amber \(tag)quartz")
    let csv = try fixture(tag + "-Shipping.csv", "item,count\nSailboat,12")
    let exact = try fixture(tag + "quartz.txt", "Synthetic filename match")
    let code = try fixture(tag + "-Compass.swift", "// sample, never run")
    let accents = try fixture(tag + "-Café.txt", "A fictional café")
    let twins = [try fixture(tag + "-Twin.txt","Dock"),try fixture(tag + "-Twin.txt","Deck",sub:true)]
    let batch = try (1...15).map { try fixture(tag + "-Series-\($0).txt", "Synthetic note \($0)") }
    let index = Process()
    index.executableURL = URL(fileURLWithPath: "/usr/bin/mdimport")
    index.arguments = ["-i",root.path]
    try index.run()
    index.waitUntilExit()
    guard index.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
    let engine = Downloads()
    defer { engine.stop() }
    func results(_ query: String, _ scope: FileScope = .downloads, contents: Bool = false) async -> [DownloadDocument]? {
        engine.search(query, scope: scope, includeContents: contents)
        let until = Date().addingTimeInterval(12)
        while engine.loading && Date() < until { try? await Task.sleep(nanoseconds: 50_000_000) }
        guard !engine.loading, !engine.failed,
              engine.documents.allSatisfy({ $0.url.path.hasPrefix(root.path + "/") }) else { return nil }
        return engine.documents
    }
    func same(_ output: [DownloadDocument]?, _ expected: [URL]) -> Bool {
        guard let output, output.count == expected.count else { return false }
        return Set(output.map { $0.url.path }) == Set(expected.map(\.path))
    }
    // Let Spotlight converge before measuring. A timeout never turns into a pass.
    let until = Date().addingTimeInterval(25)
    while Date() < until {
        if same(await results(tag + "amber", contents: true), [content]),
           same(await results(tag + "opal", contents: true), [brief]),
           await results(tag + " series")?.count == 12 { break }
        try await Task.sleep(nanoseconds: 350_000_000)
    }
    check("A nested PDF is found by project, type and folder",
          same(await results("find my pdf for \(tag) Quasar in downloads", .mac, contents: true), [brief]))
    check("A file type alone disambiguates the related text file", same(await results("\(tag) quasar txt"), [notes]))
    check("A common filename stem returns both document types", same(await results("\(tag) brief"), [brief, notes]))
    check("This Mac finds a CSV in a generated subfolder", same(await results("\(tag) shipping", .mac), [csv]))
    let sheet = await results("\(tag) csv")
    check("A CSV with a familiar extension supports opening", same(sheet,[csv]) && sheet?.first?.canOpen == true)
    let source = await results("\(tag) compass")
    check("Source file results are reveal-only", same(source,[code]) && source?.first?.canOpen == false)
    check("A content-only token is absent when indexing text is disabled", same(await results(tag + "amber"), []))
    let body = await results(tag + "amber", contents: true)
    check("A token inside a text file gets a content badge", same(body,[content]) && body?.first?.contentMatch == true)
    let pdfText = await results(tag + "opal pdf", contents: true)
    check("A token only in the PDF body matches a PDF query", same(pdfText,[brief]) && pdfText?.first?.contentMatch == true)
    check("A PDF body match cannot satisfy the TXT filter", same(await results(tag + "opal txt", contents: true), []))
    let sorted = await results(tag + "quartz", contents: true)
    check("A filename match precedes a content-only match without duplicates",
          sorted?.map(\.url) == [exact, content] && sorted?.map(\.contentMatch) == [false, true])
    check("Filename and body terms can both be required", same(await results(tag + " volcano pdf", contents: true), [brief]))
    check("Accent-insensitive filename search works with decomposed text", same(await results(tag + " cafe"), [accents]))
    check("Identical filenames in different folders remain distinct", same(await results(tag + " twin"), twins))
    check("An explicit Documents scope excludes generated downloads", same(await results(tag + " quasar", .documents), []))
    check("An inferred Desktop scope excludes generated downloads", same(await results(tag + " brief on desktop", .mac), []))
    let many = await results(tag + " series", contents: true)
    check("Fifteen indexed matches yield twelve unique rows and an overflow signal",
          many?.count == 12 && Set(many?.map(\.url) ?? []).count == 12 &&
          many?.allSatisfy { batch.contains($0.url) } == true && engine.total > 12)
    check("A contradictory pair of project terms gives no result", same(await results(tag + " quasar shipping", contents: true), []))
    engine.search(tag + " series", scope: .downloads)
    check("Replacing a pending search discards all earlier hits", same(await results(tag + " shipping"), [csv]))
    engine.search(tag + " twin", scope: .downloads)
    engine.stop()
    try await Task.sleep(nanoseconds: 350_000_000)
    check("Stopping a debounced query prevents delayed results", !engine.loading && !engine.failed && engine.documents.isEmpty && engine.total == 0)
}
