import Foundation

/// How a website request travels: the typed route, the spoken route, and the one
/// spelling question a model may answer. Nothing is opened and no model is asked.
@main struct WebRouteTests {
    static func label(_ intent: VoiceIntent) -> String {
        switch intent {
        case .launch(let app): return "launch:\(app.id)"
        case .navigation(let app, let action): return "navigation:\(app.id):\(action)"
        case .screen(let app): return "screen:\(app.id)"
        case .web(let request): return "web:\(request.site)"
        case .place(let request): return "place:\(request.place.name)"
        case .local: return "local"
        case .review: return "review"
        }
    }
    static func main() {
        setbuf(stdout, nil)
        var checks = 0
        func check(_ condition: Bool, _ what: String, line: UInt = #line) {
            precondition(condition, "line \(line): \(what)")
            checks += 1
        }
        let example = "open ozbagain site in chroem and search for hisese tv"
        let read = WebRequest(site: "ozbagain", browser: "Google Chrome", query: "hisese tv", marked: true)

        // The typed route: Find Work, the assistant's field and the App Library field.
        check(AssistantRoute.parse(example) == .web(read), "the example is a website request, not a file search")
        check(AssistantRoute.parse("search ozbargain for hisense tv") == .web(WebRequest(site: "ozbargain", browser: nil, query: "hisense tv", marked: true)), "search <site> for <words>")
        check(AssistantRoute.parse("search for minimise all PaperKite windows") == .search("minimise all PaperKite windows"), "a file search stays a search")
        check(AssistantRoute.parse("open workspace Falcon") == .resume("Falcon") && AssistantRoute.parse("open apps") == .apps, "MissionX's own words come first")
        check(AssistantRoute.parse("show chrome") == .command("show chrome"), "a window command stays a command")
        check(AssistantRoute.parse("open quarterly proposal") == .search("open quarterly proposal"), "opening a document stays a search")
        // Turned off in the menu, everything goes where it went before.
        UserDefaults.standard.register(defaults: [WebRequest.key: false])
        check(AssistantRoute.parse(example) == .search(example), "turned off: the same sentence is a search again")
        // Find Work asks what the text would be if it were on, to show the turned-off notice for nothing else.
        check(AssistantRoute.parse(example, web: true) == .web(read), "turned off: still known as a website request")
        check(AssistantRoute.parse("open netflix", web: true) == .web(WebRequest(site: "netflix", browser: nil, query: nil, marked: false)), "a bare site name too, unmarked")
        for text in ["netflix", "find netflix", "open quarterly proposal", "search downloads for invoices"] {
            if case .search = AssistantRoute.parse(text, web: true) { checks += 1 } else { check(false, "an ordinary search is never blocked: \(text)") }
        }
        UserDefaults.standard.register(defaults: [WebRequest.key: true])
        check(AssistantRoute.parse(example) == .web(read), "turned on again")

        // The spoken route. Plain code decides these, so a model must not be asked.
        let apps = InstalledLibrary.scan()
        func code(_ phrase: String) -> String {
            label(VoiceIntent.resolve(phrase, apps: apps, ask: { _ in preconditionFailure("the model was asked: \(phrase)") }))
        }
        check(code(example) == "web:ozbagain", "the example, spoken")
        check(code("Open ozbargain and search for hisense tv") == "web:ozbargain", "a spoken site search")
        check(code("Find hisense tv on ozbargain") == "web:ozbargain", "find <words> on <site>, spoken")
        check(code("Go to github.com") == "web:github.com", "a spoken address")
        check(code("Open the frobnicate website") == "web:frobnicate", "an unknown site with the word website")
        // A browser that is installed is also an app. The request still opens a website in it.
        check(code("In Safari open github") == "web:github", "a browser named first")
        check(code("Open Safari and search for tide times") == "web:", "a web search in a named browser")
        check(code("Open github in Safari") == "web:github", "a browser named last")
        check(code("Open Safari") == "launch:com.apple.Safari", "opening the browser alone is unchanged")
        // An unfinished or risky request stops for review, as any other spoken request does.
        check(code("Open ozbargain and search for") == "review", "an unfinished request")
        check(code("Open ozbargain and search for my bank password") == "review", "risky words")
        check(code("Maybe open ozbargain and search for kettles") == "review", "a hedged request")
        check(code("Open file:///etc/passwd") == "web:file:///etc/passwd", "a non-web address is read")
        check(WebPlan.make(WebRequest.parse("Open file:///etc/passwd")!) == .refused(WebPlan.schemeRefusal), "and then refused")
        // Searches and apps go where they went before.
        check(code("Search for the bank update script") == "local" && code("Find my proposal") == "local", "file searches are unchanged")
        check(code("Open Calculator") == "launch:com.apple.calculator", "opening an app is unchanged")
        // A bare name that is both a site and an installed app stays the app.
        let named = { (name: String) in apps.contains { $0.names.prefix(3).contains { $0.lowercased() == name } } }
        for (name, id) in [("spotify", "spotify"), ("netflix", "netflix"), ("claude", "claude"), ("chatgpt", "chatgpt")] {
            if named(name), let app = apps.first(where: { $0.names.prefix(3).contains { $0.lowercased() == name } }) {
                check(code("Open \(name)") == "launch:\(app.id)", "the installed \(name) app wins over the site")
                check(code("Open the \(name) website") == "web:\(name)", "the word website picks the site")
            } else {
                check(code("Open \(name)") == "web:\(name)", "with no \(name) app, the site opens")
            }
            _ = id
        }

        // The one model question: spelling. The answer is checked and only ever offered.
        func suggest(_ request: WebRequest, _ answer: String) -> WebAssist.Suggestion? {
            WebAssist.suggest(request) { prompt, _ in
                precondition(prompt.contains("untrusted data"), "the prompt marks its data")
                return answer
            }
        }
        let prompt = WebAssist.prompt(read) ?? ""
        check(prompt.contains("\"words\":\"hisese tv\"") && !prompt.contains("\"sites\""), "a placed site sends the words and no site list")
        check(WebAssist.prompt(WebRequest(site: "youtube", browser: nil, query: nil, marked: true)) == nil, "nothing to check, nothing asked")
        check(WebAssist.question(read) == nil, "no typed question when the rules placed the site")
        check(!prompt.contains("ozbagain"), "a site the rules placed is not sent")
        let path = WebAssist.prompt(WebRequest(site: "example.com/private/customer-123", browser: nil, query: "invoce", marked: true)) ?? ""
        check(path.contains("invoce") && !path.contains("customer-123") && !path.contains("example.com"), "a typed address is never sent to a model")
        let fixed = suggest(read, "{\"site\":\"none\",\"words\":\"hisense tv\"}")
        check(fixed == WebAssist.Suggestion(site: nil, words: "hisense tv"), "a respelling is accepted")
        var better = read
        better.query = fixed?.words
        if case .open(let target) = WebPlan.make(better, region: "AU") {
            check(target.url.absoluteString == "https://www.ozbargain.com.au/search/node/hisense%20tv", "the suggested address is OzBargain's search for the corrected words")
        } else { check(false, "the suggestion has a plan") }
        for answer in ["{\"site\":\"none\",\"words\":\"hisese tv\"}", "{\"site\":\"none\",\"words\":\"hisense tv cheap\"}",
                       "{\"site\":\"none\",\"words\":\"tv hisense\"}", "{\"site\":\"none\",\"words\":\"sony tv\"}",
                       "{\"site\":\"none\",\"words\":\"hisense\"}", "{\"site\":\"none\",\"words\":\"https://evil.example tv\"}",
                       "{\"site\":\"none\",\"words\":\"hisense tv\",\"url\":\"https://evil.example\"}", "{\"words\":\"hisense tv\"}",
                       "hisense tv", "{\"site\":\"none\",\"words\":7}", "", "{\"site\":\"ozbargain\",\"words\":\"hisese tv\"}"] {
            check(suggest(read, answer) == nil, "no suggestion from \(answer)")
        }
        check(WebAssist.respelt("samsung fridge", from: "samsng fridge") == "samsung fridge", "one letter added")
        check(WebAssist.respelt("Panasonic", from: "panasnoic") == "Panasonic", "two letters swapped")
        check(WebAssist.respelt("tasting testing", from: "testing tasting") == nil && WebAssist.respelt("tasting testing samsung", from: "testing tasting samsng") == nil, "near-identical words cannot trade places")
        check(WebAssist.respelt("kettle kettle", from: "kettle ketle") == "kettle kettle", "a correction may repeat a word that was already right")
        check(WebAssist.respelt("car food", from: "cat food") == nil, "a short word is never changed")
        check(WebAssist.respelt("TV", from: "tv") == nil, "a change of case alone is not a suggestion")
        check(WebAssist.respelt("hisense tv", from: "hisese  tv") == "hisense tv", "extra spaces do not matter")
        // A site name the rules could not place: the model may only pick from the table.
        let loose = WebRequest(site: "the bargain place", browser: nil, query: "kettle", marked: true)
        check(WebAssist.unplaced(loose) && (WebAssist.prompt(loose) ?? "").contains("\"sites\""), "an unplaced site sends the site list")
        check(suggest(loose, "{\"site\":\"ozbargain\",\"words\":\"kettle\"}") == WebAssist.Suggestion(site: "ozbargain", words: nil), "a site from the table is accepted")
        check(suggest(loose, "{\"site\":\"evil.example\",\"words\":\"kettle\"}") == nil, "a site that is not in the table is ignored")
        check(suggest(loose, "{\"site\":\"https://evil.example/\",\"words\":\"kettle\"}") == nil, "an address is never taken from the model")
        if case .open(let target) = WebPlan.make(loose, region: "AU", site: "ozbargain") {
            check(target.url.absoluteString == "https://www.ozbargain.com.au/search/node/kettle" && target.written == "the bargain place", "a chosen site uses its own fixed address")
        } else { check(false, "a chosen site has a plan") }
        check(!WebAssist.unplaced(WebRequest(site: "example.com", browser: nil, query: "x", marked: true)), "a typed address is never sent as a name")
        // The same choice for a model that answers with fixed options.
        if let question = WebAssist.question(loose) {
            let criteria = question.questions["site"]?["criteria"] as? [String: Any] ?? [:]
            check(criteria["none"] != nil && criteria["ozbargain"] != nil && criteria.count == WebSite.table.count + 1, "the options are the table and none")
            let sure = question.render(["site": ["type": "choice", "choice": "ozbargain", "confidence": 0.9]]) ?? ""
            check(WebAssist.read(sure, for: loose) == WebAssist.Suggestion(site: "ozbargain", words: nil), "a sure choice is accepted")
            let unsure = question.render(["site": ["type": "choice", "choice": "ozbargain", "confidence": 0.3]]) ?? ""
            check(WebAssist.read(unsure, for: loose) == nil, "an unsure choice is not")
        } else { check(false, "an unplaced site has a typed question") }
        print("\(checks) web route checks passed; nothing was opened and no model was asked.")
    }
}
