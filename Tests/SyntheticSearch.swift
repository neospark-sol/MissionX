import Foundation

func syntheticSearch(_ check: (String, Bool) -> Void) {
    let entries = [
        WorkItem(app: "Notes", title: "Crème brûlée — Saffron"),
        WorkItem(app: "Safari", title: "Polar · Coffee roasters"),
        WorkItem(app: "Keynote", title: "Polar · Saffron · winter menu"),
        WorkItem(app: "Arc", title: "Tracking issue #735"),
        WorkItem(app: "Orbit", title: "春の庭 2027"),
        WorkItem(app: "Beacon", title: "C++ starter guide"),
        WorkItem(app: "Radar", title: "winter menu tasting"),
        WorkItem(app: "Radar", title: "winter stock"),
        WorkItem(app: "Arc", title: "Close all Safari windows")
    ]
    func direct(_ text: String) -> [Int] { WorkSearch.direct(text, in: entries) }
    func rank(_ names: [String], _ keywords: [String], _ query: String = "") -> [Int] {
        WorkSearch.rank(WorkTerms(names: names, keywords: keywords), for: query, in: entries)
    }
    check("A folded accent matches the original French title", direct("creme brulee") == [0])
    check("Non-Latin title and year survive tokenization", direct("2027 春の庭") == [4])
    check("Punctuation in a language name is literal", direct("c++") == [5])
    check("An issue number keeps its hash sign", direct("#735") == [3])
    check("A newline and tab separate required words", direct("menu\n\tPOLAR") == [2])
    check("Terms from different windows cannot combine", direct("stock roasters").isEmpty)
    check("A command-shaped title remains a search match", direct("close all safari windows") == [8])
    check("An exact keyword tie preserves catalogue order", rank([], ["winter"]) == [2,6,7])
    check("More matched keywords outrank earlier catalogue entries", rank([], ["winter", "tasting", "menu"]) == [6,2,7])
    check("Repeating a keyword cannot increase its weight", rank([], ["stock","stock","STOCK","tasting"]) == [6,7])
    check("The Apple prefix is removed from suggested app names", rank([], [" Apple Notes "]) == [0])
    check("Two project names favour windows shared by both", rank(["Polar","Saffron"], [], "Saffron and Polar") == [2,0,1])
    check("A project limits a broad keyword to its own windows", rank(["Polar"], ["winter"], "Polar winter") == [2,1])
    check("App names and window titles can contribute separately to rank", rank([], ["Arc","Tracking"]) == [3,8])
    let long = String(repeating: "z", count: 49)
    check("The 48-character keyword limit rejects a longer exact title",
          WorkSearch.rank(WorkTerms(names: [], keywords: [long]), for: "", in: [WorkItem(app: "Beacon", title: long)]).isEmpty)
}

@MainActor func syntheticModel(_ check: (String, Bool) -> Void) async {
    // These labels and the expected top result are fixed before inference.
    let items = [
        WorkItem(app: "Keynote", title: "Juniper presentation slides"),
        WorkItem(app: "Mail", title: "Re: Juniper team invitation"),
        WorkItem(app: "Numbers", title: "Harborlight inventory spreadsheet"),
        WorkItem(app: "Xcode", title: "Icicle — Renderer.swift"),
        WorkItem(app: "Calendar", title: "Copperleaf board meeting")
    ]
    let cases = [
        ("Bring up the Juniper slides in Keynote", 0),
        ("Find the Juniper invitation in my email", 1),
        ("Where is my Harborlight inventory spreadsheet?", 2),
        ("Go back to the Icicle Swift code", 3),
        ("Show the Copperleaf meeting in my calendar", 4)
    ]
    for (query, index) in cases {
        do {
            let terms = try await WorkSearch.interpret(query)
            let ranked = WorkSearch.rank(terms, for: query, in: items)
            check(query, ranked.first == index)
            if ranked.first != index { print("  Expected first index", index, "received", ranked) }
        } catch { check(query, false); print("  Model error", error) }
    }
}
