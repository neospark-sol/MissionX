import Foundation

@main
struct WorkProbe {
    static func main() async throws {
        guard WorkSearch.available else { print("Apple on-device model unavailable"); exit(2) }
        let items = [
            WorkItem(app: "Pages", title: "Orchid proposal draft"),
            WorkItem(app: "Mail", title: "Re: Orchid project pricing"),
            WorkItem(app: "Music", title: "Evening jazz"),
            WorkItem(app: "Xcode", title: "MissionX — PaletteView.swift"),
            WorkItem(app: "Terminal", title: "MissionX — swiftc"),
            WorkItem(app: "Safari", title: "Winter hiking routes"),
            WorkItem(app: "Numbers", title: "FY26 cash flow and expenditure")
        ]
        let checks = [("Get me back to the Orchid proposal", [0,1]), ("Where was I coding?", [3,4]),
                      ("Budget spreadsheet", [6]), ("Saturn telescope photos", []), ("Emails and chats", [1]), ("Writing documents", [0]), ("Meetings", []), ("Coding", [3])]
        var failed = false
        for (query, expected) in checks {
            let terms = try await WorkSearch.interpret(query)
            let matches = WorkSearch.rank(terms, for: query, in: items)
            let ok = Set(expected) == Set(matches)
            print(ok ? "PASS" : "FAIL", query, matches)
            if !ok { failed = true }
        }
        do {
            _ = try await WorkSearch.interpret(String(repeating: "🪴", count: 129))
            failed = true
        } catch WorkSearch.Failure.tooLong {
            print("PASS oversized request rejected before inference")
        }
        if failed { exit(1) }
    }
}
