import Foundation

/// How a request for a saved place travels: the typed route and the spoken route.
/// Nothing is opened, no file is read or written, and no model is asked.
@main struct AppPlaceRouteTests {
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
        func saved(_ name: String, _ link: String) -> AppPlace {
            guard case .success(let place) = AppPlaces.make(name: name, link: link, among: []) else { preconditionFailure("not saved: \(link)") }
            return place
        }
        let guid = "11111111-2222-3333-4444-555555555555"
        let marketing = saved("Marketing", "https://teams.microsoft.com/l/channel/19%3Aabc%40thread.tacv2/Marketing?groupId=\(guid)&tenantId=\(guid)")
        let payroll = saved("Payroll password", "https://teams.microsoft.com/l/chat/19:abc@thread.v2/conversations")
        let github = saved("GitHub", "https://teams.microsoft.com/l/chat/19:def@thread.v2/conversations")
        let finance = saved("Finance", "https://contoso.sharepoint.com/sites/Finance")
        let apps = InstalledLibrary.scan()
        let phrase = "Open the Marketing channel in Teams"
        let phrases = [phrase, "Go to the Finance site in SharePoint", "Open Teams", "Open calendar in Teams", "open github",
                       "Open GitHub in Teams", "open ozbargain and search for hisense tv", "show chrome", "open quarterly proposal"]
        /// What plain code decides, and "asks" when it would have gone on to a model.
        func code(_ text: String) -> String {
            var asked = false
            let intent = VoiceIntent.resolve(text, apps: apps, ask: { _ in asked = true; return "{\"kind\":\"review\",\"action\":\"\"}" })
            return asked ? "asks" : label(intent)
        }

        // Nothing saved: every request goes where it went before this was added.
        check(AppPlaces.current.isEmpty, "a test starts with no saved places")
        check(AssistantRoute.parse(phrase) == .search(phrase), "typed with nothing saved, it is not a place request")
        let before = phrases.map(code), typedBefore = phrases.map(AssistantRoute.parse)
        check(!before.contains { $0.hasPrefix("place:") }, "spoken with nothing saved, nothing is a place request")

        // Saved: the request is read in plain code, and a model is never asked about it.
        AppPlaces.current = [marketing, payroll, github, finance]
        check(AppPlaces.current.count == 4, "four places are in use")
        check(AssistantRoute.parse(phrase) == .place(AppPlaceRequest(place: marketing, written: nil)), "typed, it is a place request")
        check(code(phrase) == "place:Marketing", "spoken, plain code decides it")
        check(code("Go to the Finance site in SharePoint") == "place:Finance", "a SharePoint site, spoken")
        check(code("Open GitHub in Teams") == "place:GitHub", "a place whose name is also a website, with its app named")
        check(AssistantRoute.parse("open the marketting channel in teams") == .place(AppPlaceRequest(place: marketing, written: "marketting channel")), "a near spelling keeps what was written")
        // Everything else is unchanged by having places saved.
        for (index, text) in phrases.enumerated() where ![phrase, "Go to the Finance site in SharePoint", "Open GitHub in Teams"].contains(text) {
            check(code(text) == before[index], "spoken, unchanged by saved places: \(text)")
            check(AssistantRoute.parse(text) == typedBefore[index], "typed, unchanged by saved places: \(text)")
        }
        if case .web(let request) = AssistantRoute.parse("open github") { check(request.site == "github", "the website of the same name still opens as a website") }
        else { check(false, "open github is still a website request") }
        // A near spelling gives way to a place the app itself lists. The exact name comes first.
        let calendars = saved("Calendars", "https://teams.microsoft.com/l/chat/19:cal@thread.v2/conversations")
        let calendar = saved("Calendar", "https://teams.microsoft.com/l/chat/19:cal@thread.v2/conversations")
        let listed = before[3]
        AppPlaces.current = [marketing, calendars]
        check(AssistantRoute.parse("Open calendar in Teams") == .place(AppPlaceRequest(place: calendars, written: "calendar")), "typed, the near match is flagged with what was written")
        check(listed.hasPrefix("navigation:") ? code("Open calendar in Teams") == listed : code("Open calendar in Teams") == "place:Calendars", "spoken, the app's own Calendar comes before a near match")
        check(code("Open calendars in Teams") == "place:Calendars", "the exact saved name still opens the saved place")
        check(code("Open the Marketing chat in Teams") == "place:Marketing", "a kind word that does not fit is still this place, to be checked on the panel")
        AppPlaces.current = [marketing, calendar]
        check(code("Open calendar in Teams") == "place:Calendar", "a place saved under exactly that name comes first")
        AppPlaces.current = [marketing, payroll, github, finance]
        // A risky word, or a request that is not finished, stops for review as before.
        check(code("Open the payroll password chat in Teams") == "review", "a saved name with a risky word in it still stops for review")
        check(code("Open the Marketing channel in") != "place:Marketing" && code("Open the Marketing channel in Teams and") != "place:Marketing", "an unfinished request is not a place request")
        check(code("Don't open the Marketing channel in Teams") != "place:Marketing", "a negated request is not a place request")
        check(code("Open the Marketing channel in Teams and send hello to Sam") != "place:Marketing", "a request that also sends something is not a place request")
        // The list in use holds only places that pass every check.
        AppPlaces.current = [marketing, AppPlace(name: "Call", pattern: "teams.chat", values: ["chat": "0/0?users=a@example.com"]), marketing]
        check(AppPlaces.current == [marketing], "an unchecked place and a second copy are not taken into use")
        let counted = AppPlaces.generation
        AppPlaces.current = []
        check(AssistantRoute.parse(phrase) == .search(phrase), "with the list emptied, it is a search again")
        check(AppPlaces.generation == counted + 1, "each change to the list is counted, so a kept reading of a request is dropped")

        print("App place route checks passed: \(checks)")
    }
}
