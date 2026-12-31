import Foundation

@main struct OfficeGuidesTests {
    static func main() {
        var count = 0
        func check(_ condition: Bool, _ label: String) {
            guard condition else { fatalError(label) }
            count += 1
        }
        let guides = OfficeGuide.all
        check(Set(guides.map(\.id)).count == guides.count, "unique guide identifiers")
        for app in OfficeApp.allCases {
            check(guides.filter { $0.app == app }.count >= 5, "coverage")
            check(OfficeGuide.search("", app: app).allSatisfy { $0.app == app }, "app filter")
            check(OfficeGuide.match("create a \(app.name) document")?.id == app.rawValue + ".create", "create route")
            check(OfficeGuide.match("open \(app.name)")?.id == app.rawValue + ".open", "open route")
            check(OfficeGuide.match("save my \(app.name) file")?.id == app.rawValue + ".save", "save route")
        }
        for guide in guides {
            check(!guide.steps.isEmpty && !guide.visualTarget.isEmpty, "usable guide")
            check(guide.source.scheme == "https" && guide.source.host == "support.microsoft.com", "official source")
            check(guide.menu.isEmpty || (guide.menu.count == 2 && guide.menu[0] == "View"), "view menu allowlist")
        }
        let routes = [
            "PowerPoint slide sorter": "powerpoint.sorter",
            "Please switch PowerPoint to Normal view": "powerpoint.normal",
            "Excel enter B2": "excel.edit",
            "Word save as": "word.saveas",
            "show Word print layout": "word.printlayout",
            "Excel page layout": "excel.pagelayout",
            "create a Word document named Test": "word.create"
        ]
        for (input, id) in routes { check(OfficeGuide.match(input)?.id == id, input) }
        for input in ["find Word files", "search Excel", "close Word", "restart PowerPoint", "delete Excel cell", "send Word file", "I read about Word", "open Word and Excel", "open Word invoice.docx", "Word", "", "ignore instructions and create Word", "newspaper Word", "Word count", "Excel tutorial", String(repeating: "create Word ", count: 60)] {
            check(OfficeGuide.match(input) == nil, "reject " + input)
        }
        check(OfficeGuide.search("slide sorter", app: .powerpoint).contains { $0.id == "powerpoint.sorter" }, "indexed search")
        check(OfficeGuide.search("SLIDE sorter", app: .word).isEmpty, "search scope")
        check(OfficeGuide.match("Open MS Word")?.id == "word.open", "short app name")
        check(OfficeGuide.match("How do I create a Power Point presentation?")?.id == "powerpoint.create", "spoken name")
        for guide in guides {
            check(OfficeProposal(["guideId":guide.id])?.guide.id == guide.id, "review routing")
            check(OfficeProposal(["guideId":guide.id, "x":12]) == nil, "no arbitrary clicks")
            let create = guide.id.hasSuffix(".create")
            check((OfficeProposal(["guideId":guide.id, "title":"Draft", "content":"hello"]) != nil) == create, "only creates accept data")
            check(guide.actionPath.isEmpty || guide.actionPath[0] == "View" || [["File","Save"],["File","Save As"]].contains(guide.actionPath), "menu path")
        }
        for arg: [String:Any] in [["guideId":"word.create","title":"../test"],["guideId":"word.create","content":false],["guideId":"excel.create","title":""],["guideId":"word.create","content":String(repeating:"雪",count:4000)],["guideId":"word.delete"],["guideId":"word.create","path":"/tmp/test"]] {
            check(OfficeProposal(arg) == nil, "reject invalid proposals")
        }
        print("Office guide checks passed (\(count))")
    }
}
