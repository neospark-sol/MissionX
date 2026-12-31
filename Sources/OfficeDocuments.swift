import Foundation

enum OfficeDocuments {
    enum Failure: LocalizedError {
        case invalidInput, destination, archive
        var errorDescription: String? {
            switch self {
            case .invalidInput: return "Use a title up to 200 characters and content up to 100,000 bytes. Tables support 1,000 rows and 100 columns. Presentations support 100 slides."
            case .destination: return "Choose a new file with the matching Office extension."
            case .archive: return "The Office file could not be created."
            }
        }
    }
    static func create(app: OfficeApp, title: String, content: String, at url: URL) throws {
        guard title.count <= 200, content.utf8.count <= 100_000 else { throw Failure.invalidInput }
        let ext: String
        switch app { case .word: ext = "docx"; case .excel: ext = "xlsx"; case .powerpoint: ext = "pptx" }
        guard url.isFileURL, url.pathExtension.lowercased() == ext, !FileManager.default.fileExists(atPath: url.path) else { throw Failure.destination }
        try archive(app: app, title: title, content: content).write(to: url, options: .withoutOverwriting)
    }

    static func archive(app: OfficeApp, title: String, content: String) throws -> Data {
        guard title.count <= 200, content.utf8.count <= 100_000 else { throw Failure.invalidInput }
        let files: [String: String]
        switch app {
        case .word: files = word(title, content)
        case .excel: files = try excel(title, content)
        case .powerpoint: files = try powerpoint(title, content)
        }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: scratch) }
        let package = scratch.appendingPathComponent("package")
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: false)
        for (path, xml) in files {
            let target = package.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(xml.utf8).write(to: target, options: .withoutOverwriting)
        }
        let archive = scratch.appendingPathComponent("document.zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-q", "-X", "-r", archive.path, "."]
        process.currentDirectoryURL = package
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.archive }
        return try Data(contentsOf: archive)
    }
    private static func xml(_ value: String) -> String {
        String(String.UnicodeScalarView(value.unicodeScalars.filter {
            [9, 10, 13].contains($0.value) || (0x20...0xD7FF).contains($0.value) ||
            (0xE000...0xFFFD).contains($0.value) || (0x10000...0x10FFFF).contains($0.value)
        })).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "'", with: "&apos;")
    }
    private static func types(_ entries: [(String, String)]) -> String {
        "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>" + entries.map { "<Override PartName=\"/\($0.0)\" ContentType=\"application/vnd.openxmlformats-officedocument.\($0.1)+xml\"/>" }.joined() + "</Types>"
    }
    private static func rels(_ entries: [(String, String, String)]) -> String {
        "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" + entries.map { "<Relationship Id=\"\($0.0)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/\($0.1)\" Target=\"\($0.2)\"/>" }.joined() + "</Relationships>"
    }
    private static func word(_ title: String, _ content: String) -> [String: String] {
        let paragraphs = ([title] + content.components(separatedBy: .newlines)).enumerated().map { i, text in
            "<w:p><w:r>\(i == 0 ? "<w:rPr><w:b/><w:sz w:val=\"36\"/></w:rPr>" : "")<w:t xml:space=\"preserve\">\(xml(text))</w:t></w:r></w:p>"
        }.joined()
        return ["[Content_Types].xml": types([("word/document.xml", "wordprocessingml.document.main"), ("word/settings.xml", "wordprocessingml.settings")]),
                "_rels/.rels": rels([("rId1", "officeDocument", "word/document.xml")]),
                "word/_rels/document.xml.rels": rels([("rId1", "settings", "settings.xml")]),
                "word/settings.xml": #"<w:settings xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:compat><w:compatSetting w:name="compatibilityMode" w:uri="http://schemas.microsoft.com/office/word" w:val="15"/></w:compat></w:settings>"#,
                "word/document.xml": "<w:document xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"><w:body>\(paragraphs)<w:sectPr><w:pgSz w:w=\"12240\" w:h=\"15840\"/><w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\"/></w:sectPr></w:body></w:document>"]
    }
    static func rows(_ input: String) throws -> [[String]] {
        let separator: Character = input.contains("\t") ? "\t" : ","
        let chars = Array(input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
        var result: [[String]] = [], row: [String] = [], field = "", quoted = false, i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\"" {
                if quoted && i + 1 < chars.count && chars[i + 1] == "\"" { field.append("\""); i += 1 }
                else if quoted || field.isEmpty { quoted.toggle() }
                else { field.append(c) }
            } else if c == separator && !quoted { row.append(field); field = "" }
            else if c == "\n" && !quoted { row.append(field); result.append(row); row = []; field = "" }
            else { field.append(c) }
            guard result.count <= 1000, row.count < 100, field.utf16.count <= 32767 else { throw Failure.invalidInput }
            i += 1
        }
        guard !quoted else { throw Failure.invalidInput }
        if !field.isEmpty || !row.isEmpty || result.isEmpty { row.append(field); result.append(row) }
        guard result.count <= 1000 else { throw Failure.invalidInput }
        return result
    }
    private static func column(_ index: Int) -> String {
        var n = index + 1, text = ""
        while n > 0 { n -= 1; text = String(UnicodeScalar(65 + n % 26)!) + text; n /= 26 }
        return text
    }
    private static func excel(_ title: String, _ content: String) throws -> [String: String] {
        let cells = try rows(content.isEmpty ? title : content).enumerated().map { r, values in
            "<row r=\"\(r + 1)\">" + values.enumerated().map { c, text in
                "<c r=\"\(column(c))\(r + 1)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(xml(text))</t></is></c>"
            }.joined() + "</row>"
        }.joined()
        return ["[Content_Types].xml": types([("xl/workbook.xml", "spreadsheetml.sheet.main"), ("xl/worksheets/sheet1.xml", "spreadsheetml.worksheet")]),
                "_rels/.rels": rels([("rId1", "officeDocument", "xl/workbook.xml")]),
                "xl/_rels/workbook.xml.rels": rels([("rId1", "worksheet", "worksheets/sheet1.xml")]),
                "xl/workbook.xml": "<workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheets><sheet name=\"Sheet1\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>",
                "xl/worksheets/sheet1.xml": "<worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>\(cells)</sheetData></worksheet>"]
    }
    private static func powerpoint(_ title: String, _ content: String) throws -> [String: String] {
        let lines = content.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let slides = lines.isEmpty ? [title] : lines
        guard slides.count <= 100 else { throw Failure.invalidInput }
        var files = [
            "_rels/.rels": rels([("rId1", "officeDocument", "ppt/presentation.xml")]),
            "ppt/presentation.xml": "<p:presentation xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><p:sldMasterIdLst><p:sldMasterId id=\"2147483648\" r:id=\"rIdMaster\"/></p:sldMasterIdLst><p:sldIdLst>" + slides.indices.map { "<p:sldId id=\"\(256 + $0)\" r:id=\"rId\($0 + 1)\"/>" }.joined() + "</p:sldIdLst><p:sldSz cx=\"12192000\" cy=\"6858000\"/><p:notesSz cx=\"6858000\" cy=\"9144000\"/></p:presentation>",
            "ppt/_rels/presentation.xml.rels": rels([("rIdMaster", "slideMaster", "slideMasters/slideMaster1.xml")] + slides.indices.map { ("rId\($0 + 1)", "slide", "slides/slide\($0 + 1).xml") })
        ]
        let tree = "<p:spTree><p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/></p:spTree>"
        let colors = "<a:clrMap accent1=\"accent1\" accent2=\"accent2\" accent3=\"accent3\" accent4=\"accent4\" accent5=\"accent5\" accent6=\"accent6\" bg1=\"lt1\" bg2=\"lt2\" folHlink=\"folHlink\" hlink=\"hlink\" tx1=\"dk1\" tx2=\"dk2\"/>"
        files["ppt/slideMasters/slideMaster1.xml"] = "<p:sldMaster xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val=\"FFFFFF\"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>\(tree)</p:cSld>\(colors.replacingOccurrences(of: "a:clrMap", with: "p:clrMap"))<p:sldLayoutIdLst><p:sldLayoutId id=\"2147483649\" r:id=\"rId1\"/></p:sldLayoutIdLst><p:txStyles><p:titleStyle/><p:bodyStyle/><p:otherStyle/></p:txStyles></p:sldMaster>"
        files["ppt/slideMasters/_rels/slideMaster1.xml.rels"] = rels([("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml"), ("rId2", "theme", "../theme/theme1.xml")])
        files["ppt/slideLayouts/slideLayout1.xml"] = "<p:sldLayout xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" type=\"blank\" preserve=\"1\"><p:cSld name=\"Blank\">\(tree)</p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>"
        files["ppt/slideLayouts/_rels/slideLayout1.xml.rels"] = rels([("rId1", "slideMaster", "../slideMasters/slideMaster1.xml")])
        // PowerPoint requires a theme reachable from the master, even for blank layouts.
        files["ppt/theme/theme1.xml"] = presentationTheme()
        var overrides = [("ppt/presentation.xml", "presentationml.presentation.main"), ("ppt/slideMasters/slideMaster1.xml", "presentationml.slideMaster"), ("ppt/slideLayouts/slideLayout1.xml", "presentationml.slideLayout"), ("ppt/theme/theme1.xml", "theme")]
        for (i, line) in slides.enumerated() {
            let parts = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map { String($0).trimmingCharacters(in: .whitespaces) }
            let shapes = parts.enumerated().map { j, text in
                "<p:sp><p:nvSpPr><p:cNvPr id=\"\(j + 2)\" name=\"Text \(j + 1)\"/><p:cNvSpPr txBox=\"1\"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"914400\" y=\"\(j == 0 ? 914400 : 2743200)\"/><a:ext cx=\"10363200\" cy=\"1828800\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom><a:noFill/></p:spPr><p:txBody><a:bodyPr wrap=\"square\"/><a:lstStyle/><a:p><a:r><a:rPr lang=\"en-US\" sz=\"\(j == 0 ? 3600 : 2400)\"/><a:t>\(xml(text))</a:t></a:r></a:p></p:txBody></p:sp>"
            }.joined()
            let path = "ppt/slides/slide\(i + 1).xml"
            files[path] = "<p:sld xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id=\"1\" name=\"\"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>\(shapes)</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>"
            files["ppt/slides/_rels/slide\(i + 1).xml.rels"] = rels([("rId1", "slideLayout", "../slideLayouts/slideLayout1.xml"), ("rId2", "theme", "../theme/theme1.xml")])
            overrides.append((path, "presentationml.slide"))
        }
        files["[Content_Types].xml"] = types(overrides)
        return files
    }
    private static func presentationTheme() -> String {
        let colors: [(String, String)] = [
            ("dk1", "000000"), ("lt1", "FFFFFF"), ("dk2", "1F2937"), ("lt2", "F3F4F6"),
            ("accent1", "2563EB"), ("accent2", "059669"), ("accent3", "D97706"),
            ("accent4", "7C3AED"), ("accent5", "DB2777"), ("accent6", "0891B2"),
            ("hlink", "2563EB"), ("folHlink", "7C3AED")
        ]
        let colorScheme = colors.map { "<a:\($0.0)><a:srgbClr val=\"\($0.1)\"/></a:\($0.0)>" }.joined()
        let font = "<a:latin typeface=\"Arial\"/><a:ea typeface=\"\"/><a:cs typeface=\"\"/>"
        let fill = "<a:solidFill><a:schemeClr val=\"phClr\"/></a:solidFill>"
        let fills = String(repeating: fill, count: 3)
        let lines = [9525, 25400, 38100].map {
            "<a:ln w=\"\($0)\" cap=\"flat\" cmpd=\"sng\" algn=\"ctr\">\(fill)<a:prstDash val=\"solid\"/><a:miter lim=\"800000\"/></a:ln>"
        }.joined()
        let effects = String(repeating: "<a:effectStyle><a:effectLst/></a:effectStyle>", count: 3)
        return "<a:theme xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" name=\"MissionX\"><a:themeElements><a:clrScheme name=\"MissionX\">\(colorScheme)</a:clrScheme><a:fontScheme name=\"Arial\"><a:majorFont>\(font)</a:majorFont><a:minorFont>\(font)</a:minorFont></a:fontScheme><a:fmtScheme name=\"MissionX\"><a:fillStyleLst>\(fills)</a:fillStyleLst><a:lnStyleLst>\(lines)</a:lnStyleLst><a:effectStyleLst>\(effects)</a:effectStyleLst><a:bgFillStyleLst>\(fills)</a:bgFillStyleLst></a:fmtScheme></a:themeElements><a:objectDefaults/><a:extraClrSchemeLst/></a:theme>"
    }

}
