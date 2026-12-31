import Foundation

@main struct OfficeDocumentsTests {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var checks = 0
        func check(_ value: Bool) { precondition(value); checks += 1 }
        func rejects(_ operation: () throws -> Void) {
            do { try operation(); preconditionFailure("Expected rejection") } catch { checks += 1 }
        }
        check(try OfficeDocuments.rows("a,\"b,c\",\"d\"\"e\"\n1,2,3") == [["a","b,c","d\"e"],["1","2","3"]])
        check(try OfficeDocuments.rows("a\tb\r\n1\t2\r") == [["a","b"],["1","2"]])
        check(try OfficeDocuments.rows("\"line1\nline2\",x") == [["line1\nline2","x"]])
        rejects { _ = try OfficeDocuments.rows("\"open") }
        rejects { _ = try OfficeDocuments.rows(String(repeating: "x,", count: 100)) }
        rejects { _ = try OfficeDocuments.rows(String(repeating: "x\n", count: 1001)) }
        rejects { _ = try OfficeDocuments.rows(String(repeating: "x", count: 32768)) }
        for (app, ext, content) in [(OfficeApp.word, "docx", "Body & <tag>\nUnicode café 🚀\u{1}"), (.excel, "xlsx", "Name,Value\n\"item, one\",=2+2\n雪,@SUM(A1)"), (.powerpoint, "pptx", "Launch & learn | First <steps>\nNext | Café 🚀")] {
            let target = root.appendingPathComponent("synthetic.\(ext)")
            try OfficeDocuments.create(app: app, title: "Synthetic & <Title>", content: content, at: target)
            check(FileManager.default.fileExists(atPath: target.path))
            let prior = try Data(contentsOf: target)
            rejects { try OfficeDocuments.create(app: app, title: "overwrite", content: "", at: target) }
            check(try Data(contentsOf: target) == prior)
            rejects { try OfficeDocuments.create(app: app, title: "bad", content: "", at: root.appendingPathComponent("wrong.txt")) }
            rejects { try OfficeDocuments.create(app: app, title: String(repeating: "x", count: 201), content: "", at: root.appendingPathComponent("long.\(ext)")) }
            rejects { try OfficeDocuments.create(app: app, title: "", content: String(repeating: "x", count: 100001), at: root.appendingPathComponent("large.\(ext)")) }
        }
        try OfficeDocuments.create(app: .powerpoint, title: "Blank", content: "", at: root.appendingPathComponent("blank.pptx"))
        rejects { try OfficeDocuments.create(app: .powerpoint, title: "Too many", content: String(repeating: "slide\n", count: 101), at: root.appendingPathComponent("many.pptx")) }
        print("\(checks) Office document checks passed")
    }
}
